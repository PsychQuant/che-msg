import Foundation
@preconcurrency import TDLibKit

/// Sending local files from the user's own account (PsychQuant/che-msg#116).
extension TDLibClient {
    /// Sends `files` (already checked by `SendFileCheck`) as `kind` and waits
    /// for each file's result, at most `timeout` in all. The plan is built
    /// first, so a non-image given to `send_photo` throws before anything is
    /// sent. `FileSends` sends the groups in order and decides what is sent
    /// again and which files are not sent (#181, #205).
    public func sendFiles(
        chatId: Int64,
        files: [CheckedFile],
        kind: SendKind,
        caption: String?,
        replyToMessageId: Int64?,
        timeout: Duration
    ) async throws -> SendReport {
        try requireOpen(authorized: true)
        let groups = try SendPlan.build(files, kind: kind, caption: caption, replyTo: replyToMessageId)
        _ = try await knownChat(chatId)

        func create(_ group: SendGroup) async throws -> [Message] {
            let contents = group.files.map(Self.inputContent)
            let replyTo = group.replyToMessageId.map {
                InputMessageReplyTo.inputMessageReplyToMessage(
                    InputMessageReplyToMessage(checklistTaskId: 0, messageId: $0, quote: nil))
            }
            if contents.count == 1 {
                let message = try await tdlibCall { try await openClient.sendMessage(
                    chatId: chatId, inputMessageContent: contents[0], options: nil,
                    replyMarkup: nil, replyTo: replyTo, topicId: nil) }
                return [message]
            }
            return try await tdlibCall { try await openClient.sendMessageAlbum(
                chatId: chatId, inputMessageContents: contents, options: nil,
                replyTo: replyTo, topicId: nil) }.messages ?? []
        }

        // The results of the first group are read after the last one is
        // created, which can take longer than a result is kept (#144).
        let sending = sendResults.beginSend()
        defer { sendResults.endSend(sending) }
        // Read raw: TDLib answers `null` for a message it cannot send again (see `forwardMessages`).
        let results = await FileSends(waiter: sendResults) { [self] chatId, messageIds in
            let query = ResendMessages(chatId: chatId, messageIds: messageIds, paidMessageStarCount: 0, quote: nil)
            return try await tdlibCall { try await openClient.rawAnswer(to: query) }
        }.send(groups, timeout: timeout) { group in
            try await create(group).map { message in
                FileSends.Created(key: SendKey(chatId: message.chatId, messageId: message.id),
                                  state: SendState(message.sendingState), resendable: ResendableMessage(message))
            }
        }
        return SendReport.make(chatId: chatId, files: groups.flatMap(\.files), outcomes: results.mapValues(\.outcome),
                               waited: results.compactMapValues(\.waitedSeconds))
    }

    /// The content TDLib sends for `file`: the checked path (symlinks
    /// already resolved), the caption only where the plan put it, a photo's
    /// pixel size (TDLib requires it), and a document sent as a file without
    /// content-type detection, so it arrives as the original bytes.
    static func inputContent(_ file: PlannedFile) -> InputMessageContent {
        let caption = file.caption.map { FormattedText(entities: [], text: $0) }
        let input = InputFile.inputFileLocal(InputFileLocal(path: file.resolvedPath))
        switch file.form {
        case .photo:
            return .inputMessagePhoto(InputMessagePhoto(
                addedStickerFileIds: [], caption: caption, hasSpoiler: false,
                height: file.image?.height ?? 0, photo: input, selfDestructType: nil,
                showCaptionAboveMedia: false, thumbnail: nil, width: file.image?.width ?? 0))
        case .document:
            return .inputMessageDocument(InputMessageDocument(
                caption: caption, disableContentTypeDetection: true, document: input, thumbnail: nil))
        }
    }

    /// A request that sent nothing: TDLib's code and message, and the seconds to wait when the rate
    /// limit was the reason.
    struct Refusal {
        let code: Int
        let message: String

        var retryAfter: Double? {
            guard code == 429 else { return nil }
            return ChatArchiver.floodWaitSeconds(TDError.tdlibError(code: code, message: message)).map(Double.init)
        }
    }

    /// The refusal `error` stands for, or nil when TDLib may have accepted the request, for example
    /// because its answer could not be decoded (#205).
    static func refusal(_ error: Swift.Error) -> Refusal? {
        if case TDError.tdlibError(let code, let message) = error { return Refusal(code: code, message: message) }
        if let td = error as? TDLibKit.Error { return Refusal(code: td.code, message: td.message) }
        // `openClient` throws it before the request is made.
        if case TDError.sessionClosed = error { return Refusal(code: 0, message: error.localizedDescription) }
        return nil
    }
}
