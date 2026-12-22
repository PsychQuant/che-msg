/// The TDLib API constructor name of a message content, from the internal
/// `MessageContentType` number the cache stores (PsychQuant/che-msg#118).
///
/// Read case by case from `get_message_content_object` in `td/telegram/MessageContent.cpp`
/// of TDLib 1.8.60 (cb863c16), the TDLib the package pins; `Invoice` from
/// `InputInvoice::get_message_invoice_object`. The table is closed: it names only the
/// internal types that function turns into one constructor whatever the payload and
/// that the reader does not map to a named `type`.
///
/// `apiName(forContentType:)` is nil for the reader's named types, for a value TDLib 1.8.60 does
/// not define, and for the 12 internal types that have more than one constructor;
/// `storedRecordName` names those from the record (#137).
enum TDLibContentTypeNames {
    static func apiName(forContentType type: Int32) -> String? {
        switch type {
        case 8: return "messageContact"
        case 10: return "messageVenue"
        case 11: return "messageBasicGroupChatCreate"                 // ChatCreate
        case 12: return "messageChatChangeTitle"
        case 14: return "messageChatDeletePhoto"
        case 15: return "messageUnsupported"                          // ChatDeleteHistory
        case 16: return "messageChatAddMembers"                       // ChatAddUsers
        case 18: return "messageChatDeleteMember"                     // ChatDeleteUser
        case 19: return "messageChatUpgradeTo"                        // ChatMigrateTo
        case 20: return "messageSupergroupChatCreate"                 // ChannelCreate
        case 21: return "messageChatUpgradeFrom"                      // ChannelMigrateFrom
        case 22: return "messagePinMessage"
        case 23: return "messageGame"
        case 24: return "messageGameScore"
        case 25: return "messageScreenshotTaken"
        case 26: return "messageChatSetMessageAutoDeleteTime"         // ChatSetTtl
        case 27: return "messageUnsupported"
        case 28: return "messageCall"
        case 29: return "messageInvoice"
        case 32: return "messageContactRegistered"
        case 33: return "messageExpiredPhoto"
        case 34: return "messageExpiredVideo"
        case 36: return "messageCustomServiceAction"
        case 37: return "messageBotWriteAccessAllowed"                // WebsiteConnected
        case 38: return "messagePassportDataSent"
        case 39: return "messagePassportDataReceived"
        case 42: return "messageProximityAlertTriggered"
        case 44: return "messageInviteVideoChatParticipants"          // InviteToGroupCall
        case 45: return "messageChatSetTheme"
        case 46: return "messageWebAppDataSent"                       // WebViewDataSent
        case 47: return "messageWebAppDataReceived"                   // WebViewDataReceived
        case 48: return "messageGiftedPremium"                        // GiftPremium
        case 49: return "messageForumTopicCreated"                    // TopicCreate
        case 52: return "messageBotWriteAccessAllowed"                // WriteAccessAllowed
        case 54: return "messageBotWriteAccessAllowed"                // WebViewWriteAccessAllowed
        case 55: return "messageChatSetBackground"                    // SetBackground
        case 56: return "messageStory"
        case 57: return "messageBotWriteAccessAllowed"                // WriteAccessAllowedByRequest
        case 58: return "messagePremiumGiftCode"                      // GiftCode
        case 59: return "messageGiveaway"
        case 60: return "messageGiveawayCreated"                      // GiveawayLaunch
        case 61: return "messageGiveawayCompleted"                    // GiveawayResults
        case 62: return "messageGiveawayWinners"
        case 63: return "messageExpiredVideoNote"
        case 64: return "messageExpiredVoiceNote"
        case 65: return "messageChatBoost"                            // BoostApply
        case 67: return "messagePaidMedia"
        case 68: return "messagePaymentRefunded"
        case 69: return "messageGiftedStars"                          // GiftStars
        case 70: return "messageGiveawayPrizeStars"                   // PrizeStars
        case 71: return "messageGift"                                 // StarGift
        case 73: return "messagePaidMessagesRefunded"
        case 75: return "messageGroupCall"                            // ConferenceCall
        case 76: return "messageChecklist"                            // ToDoList
        case 77: return "messageChecklistTasksDone"                   // TodoCompletions
        case 78: return "messageChecklistTasksAdded"                  // TodoAppendTasks
        case 79: return "messageGiftedTon"                            // GiftTon
        case 80: return "messageSuggestedPostPaid"                    // SuggestedPostSuccess
        case 81: return "messageSuggestedPostRefunded"                // SuggestedPostRefund
        case 83: return "messageSuggestBirthdate"                     // SuggestBirthday
        case 84: return "messageUpgradedGiftPurchaseOffer"            // StarGiftPurchaseOffer
        case 85: return "messageUpgradedGiftPurchaseOfferRejected"    // StarGiftPurchaseOfferDeclined
        default: return nil
        }
    }
}

/// The 12 internal types with more than one constructor (#137). Layouts and bit numbers are those
/// of `parse` in the same TDLib source, for record versions 1 to 57; a TDLib update has to recheck
/// them together with the table above.
extension TDLibContentTypeNames {
    private struct UndefinedFlag: Error {}

    // `Version` in td/telegram/Version.h.
    private static let addInviteLinksRequiringApproval: Int32 = 34
    private static let supportMultipleSharedUsers: Int32 = 52
    private static let addDiceFlags: Int32 = 57
    /// `Photo::is_empty`.
    private static let emptyPhotoId: Int64 = -2

    /// The constructor TDLib gives a stored record of one of the 12 types; nil for any other type
    /// and when the record does not say. `r` stands right after the content type. Only the fields
    /// that decide are read, so `messageUnsupported`, which TDLib gives content it rejects, is
    /// returned only where those fields show it. Throws when the record ends before such a field
    /// or a flag word has a bit TDLib 1.8.60 does not define.
    ///
    /// `isBroadcastChannel` says whether the message's chat is a channel that is not a megagroup,
    /// nil when that is not known; only `PaidMessagesPrice` asks.
    static func storedRecordName(forContentType type: Int32, version: Int32, _ r: inout TLReader,
                                 isBroadcastChannel: () -> Bool?) throws -> String? {
        switch type {
        case 13:                                                      // ChatChangePhoto
            return try isEmptyPhoto(&r) ? "messageUnsupported" : "messageChatChangePhoto"
        case 17:                                                      // ChatJoinedByLink
            let f = version >= addInviteLinksRequiringApproval ? try flags(&r, defined: 1) : 0
            return isSet(f, 0) ? "messageChatJoinByRequest" : "messageChatJoinByLink"
        case 30:                                                      // PaymentSuccessful
            let f = try flags(&r, defined: 11)
            guard isSet(f, 6) else { return "messageUnsupported" }    // is_correctly_stored
            return isSet(f, 3) || isSet(f, 4) ? "messagePaymentSuccessfulBot" : "messagePaymentSuccessful"
        case 41:                                                      // Dice
            let f = version >= addDiceFlags ? try flags(&r, defined: 5) : 0
            return isSet(f, 0) ? "messageStakeDice" : "messageDice"
        case 43:                                                      // GroupCall
            let f = try flags(&r, defined: 2)
            if isSet(f, 0) { return "messageVideoChatEnded" }
            return isSet(f, 1) ? "messageVideoChatScheduled" : "messageVideoChatStarted"
        case 50:                                                      // TopicEdit
            let f = try flags(&r, defined: 6)
            if isSet(f, 1) { return "messageForumTopicIsClosedToggled" }
            // Neither the icon nor the title: the topic was hidden or shown. TDLib does not store
            // the flag for that and calls the loaded record messageForumTopicEdited.
            return isSet(f, 0) || isSet(f, 3) ? "messageForumTopicEdited" : nil
        case 51:                                                      // SuggestProfilePhoto
            return try isEmptyPhoto(&r) ? "messageUnsupported" : "messageSuggestProfilePhoto"
        case 53:                                                      // RequestedDialog
            let isOne = version >= supportMultipleSharedUsers ? isSet(try flags(&r, defined: 1), 0) : true
            let count = isOne ? 1 : try entryCount(&r, minimumSize: 8)
            guard count > 0 else { return "messageUnsupported" }
            let name = sharedDialogName(try r.int64())
            return count > 1 && name != "messageUsersShared" ? "messageUnsupported" : name
        case 66:                                                      // DialogShared
            _ = try flags(&r, defined: 0)
            guard try entryCount(&r, minimumSize: 12) > 0 else { return "messageUnsupported" }
            _ = try flags(&r, defined: 4)                             // of the first SharedDialog
            return sharedDialogName(try r.int64())
        case 72:                                                      // StarGiftUnique
            return isSet(try flags(&r, defined: 19), 6) ? "messageRefundedUpgradedGift" : "messageUpgradedGift"
        case 74:                                                      // PaidMessagesPrice
            _ = try flags(&r, defined: 1)
            return isBroadcastChannel().map { $0 ? "messageDirectMessagePriceChanged" : "messagePaidMessagePriceChanged" }
        case 82:                                                      // SuggestedPostApproval
            let f = try flags(&r, defined: 6)
            if isSet(f, 5) { return "messageSuggestedPostApprovalFailed" }
            return isSet(f, 4) ? "messageSuggestedPostDeclined" : "messageSuggestedPostApproved"
        default:
            return nil
        }
    }

    /// A flag word of which TDLib defines the lowest `bits` bits (`END_PARSE_FLAGS` rejects others).
    private static func flags(_ r: inout TLReader, defined bits: UInt32) throws -> UInt32 {
        let word = try r.uint32()
        guard word >> bits == 0 else { throw UndefinedFlag() }
        return word
    }

    private static func isSet(_ word: UInt32, _ bit: UInt32) -> Bool { word & (1 << bit) != 0 }

    /// `Photo`: flags, then the id.
    private static func isEmptyPhoto(_ r: inout TLReader) throws -> Bool {
        _ = try flags(&r, defined: 4)
        return try r.int64() == emptyPhotoId
    }

    /// The length of a vector whose entries take at least `minimumSize` bytes each.
    private static func entryCount(_ r: inout TLReader, minimumSize: Int) throws -> Int {
        let count = Int(try r.int32())
        guard count >= 0, count * minimumSize <= r.remaining else { throw TLReader.OutOfData() }
        return count
    }

    /// By the first shared chat. TDLib has no constructor for a secret chat.
    private static func sharedDialogName(_ id: Int64) -> String? {
        switch DialogKind(dialogId: id) {
        case .user: return "messageUsersShared"
        case .basicGroup, .channel: return "messageChatShared"
        case .secretChat: return nil
        case .none: return "messageUnsupported"
        }
    }
}
