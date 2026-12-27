import Foundation
import TDLibKit

/// Sending local files from the user's own account (PsychQuant/che-msg#116).
extension TDLibClient {
    /// Sends `files` (already checked by `SendFileCheck`) as `kind` and waits
    /// for each file's result, at most `timeout` in all. The plan is built
    /// first, so a non-image given to `send_photo` throws before anything is
    /// sent. Groups are sent in order; when TDLib refuses a group, it and the
    /// groups after it are reported `failed` and not sent. A file the rate
    /// limit held back is sent again within `timeout` (`FileSends`, #181).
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

        func send(_ group: SendGroup) async throws -> [Message] {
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
        var outcomes: [Int: SendOutcome] = [:]
        var created: [FileSends.File] = []
        for position in groups.indices {
            let group = groups[position]
            let messages: [Message]
            do {
                messages = try await send(group)
            } catch {
                let parts = Self.errorParts(error)
                outcomes.merge(SendReport.failing(groups[position...], code: parts.code, message: parts.message)) { $1 }
                break
            }
            for (offset, file) in group.files.enumerated() {
                guard offset < messages.count else {
                    // Among the created ones, so that its album is not sent again without it (#181).
                    created.append(FileSends.File(
                        index: file.index, group: position, key: SendKey(chatId: chatId, messageId: 0),
                        state: .failed(code: 0, message: "TDLib returned no message for this file"), resendable: nil))
                    continue
                }
                let message = messages[offset]
                created.append(FileSends.File(
                    index: file.index, group: position, key: SendKey(chatId: message.chatId, messageId: message.id),
                    state: SendState(message.sendingState), resendable: ResendableMessage(message),
                    createdAt: .now))
            }
        }
        // Read raw: TDLib answers `null` for a message it cannot send again (see `forwardMessages`).
        let settled = await FileSends(waiter: sendResults) { [self] chatId, messageIds in
            let query = ResendMessages(chatId: chatId, messageIds: messageIds, paidMessageStarCount: 0, quote: nil)
            return try await tdlibCall { try await openClient.rawAnswer(to: query) }
        }.settle(created, timeout: timeout)
        outcomes.merge(settled.mapValues(\.outcome)) { $1 }
        return SendReport.make(chatId: chatId, files: groups.flatMap(\.files), outcomes: outcomes,
                               waited: settled.compactMapValues(\.waitedSeconds))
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

    /// TDLib's code and message for a refused request; another error keeps
    /// its description with code 0.
    static func errorParts(_ error: Swift.Error) -> (code: Int, message: String) {
        if case TDError.tdlibError(let code, let message) = error { return (code, message) }
        if let td = error as? TDLibKit.Error { return (td.code, td.message) }
        return (0, error.localizedDescription)
    }
}
