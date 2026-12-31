import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// The fields of a message whose content `messageToDict` does not map (PsychQuant/che-msg#117):
/// every such message says which TDLib content it is, and seven kinds also say what is in it.
/// Synthetic values only.
final class UnmappedMessageContentTests: XCTestCase {
    private let contact = MessageContent.messageContact(MessageContact(contact: Contact(
        firstName: "Ann", lastName: "Lee", phoneNumber: "+15550100", userId: 42, vcard: "BEGIN:VCARD")))
    private let dice = MessageContent.messageDice(MessageDice(
        emoji: "🎲", finalState: nil, initialState: nil, successAnimationFrameNumber: 0, value: 5))
    private let call = MessageContent.messageCall(MessageCall(
        discardReason: .callDiscardReasonMissed, duration: 0, isVideo: true))
    private let story = MessageContent.messageStory(MessageStory(storyId: 7, storyPosterChatId: -1001, viaMention: false))
    private let venue = MessageContent.messageVenue(MessageVenue(venue: Venue(
        address: "1 Main St", id: "v1", location: Location(horizontalAccuracy: 0, latitude: 25.03, longitude: 121.56),
        provider: "foursquare", title: "Cafe", type: "")))
    private let animatedEmoji = MessageContent.messageAnimatedEmoji(MessageAnimatedEmoji(
        animatedEmoji: AnimatedEmoji(fitzpatrickType: 0, sound: nil, sticker: nil, stickerHeight: 0, stickerWidth: 0),
        emoji: "❤️"))
    private let pin = MessageContent.messagePinMessage(MessagePinMessage(messageId: 5_242_880))

    // MARK: content_type

    func testEveryUnmappedMessageNamesItsTDLibContentType() {
        XCTAssertEqual(unmappedContentFields(contact)["content_type"] as? String, "messageContact")
        XCTAssertEqual(unmappedContentFields(story)["content_type"] as? String, "messageStory")
        XCTAssertEqual(unmappedContentFields(.messageScreenshotTaken)["content_type"] as? String,
                       "messageScreenshotTaken")
        XCTAssertEqual(unmappedContentFields(.messageUnsupported)["content_type"] as? String, "messageUnsupported")
    }

    /// The name is the one TDLib itself uses: TDLibKit's own JSON encoding writes it as the
    /// value's type discriminator.
    func testConstructorNameMatchesTDLibKitsEncoding() throws {
        let samples: [MessageContent] = [contact, dice, call, story, venue, animatedEmoji, pin,
                                         .messageExpiredPhoto, .messageUnsupported, .messageContactRegistered]
        for content in samples {
            let data = try JSONEncoder().encode(content)
            let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
            XCTAssertEqual(tdlibConstructorName(content), object["@type"] as? String)
        }
        let reasons: [CallDiscardReason] = [
            .callDiscardReasonHungUp,
            // The one case with a payload: its name must come from the case label, never the payload (#117 verify).
            .callDiscardReasonUpgradeToGroupCall(CallDiscardReasonUpgradeToGroupCall(inviteLink: "https://t.me/call/secret")),
        ]
        for reason in reasons {
            let object = try JSONSerialization.jsonObject(with: JSONEncoder().encode(reason))
            XCTAssertEqual(tdlibConstructorName(reason), (object as? [String: Any])?["@type"] as? String)
        }
    }

    /// A name is an identifier, never a printed payload.
    func testConstructorNamesAreBareIdentifiers() {
        let upgrade = CallDiscardReason.callDiscardReasonUpgradeToGroupCall(
            CallDiscardReasonUpgradeToGroupCall(inviteLink: "https://t.me/call/secret"))
        let names = [contact, dice, call, story, venue, animatedEmoji, pin, .messageUnsupported].map(tdlibConstructorName)
            + [tdlibConstructorName(upgrade)]
        for name in names {
            XCTAssertNotNil(name.range(of: #"^[a-z][A-Za-z0-9]*\z"#, options: .regularExpression), name)
        }
    }

    /// Values that are not a constructor name, as a later TDLibKit could give them (#123).
    private struct Printed: CustomStringConvertible { let description: String }
    private enum Odd: CustomStringConvertible {
        case trailingLineBreak, messageÉcole, upperCase, empty
        case messageÀvec(String)
        var description: String {
            switch self {
            case .trailingLineBreak: return "messageContact\n"
            case .messageÉcole: return "messageÉcole"
            case .upperCase: return "MessageContact"
            case .empty: return ""
            case .messageÀvec(let text): return text
            }
        }
    }

    // spectra-scenario: telegram-history-export / Name that cannot be read / a printed payload is never a name
    func testAValueThatGivesNoConstructorNameIsUnknown() {
        XCTAssertEqual(tdlibConstructorName(Printed(description: #"Contact(phoneNumber: "+15550100")"#)), "unknown")
        XCTAssertEqual(tdlibConstructorName(Printed(description: "ann")), "unknown", "a one-word payload is not a name")
        XCTAssertEqual(tdlibConstructorName("ann"), "unknown")
        XCTAssertEqual(tdlibConstructorName(Contact(firstName: "Ann", lastName: "Lee", phoneNumber: "+15550100",
                                                    userId: 42, vcard: "")), "unknown", "a field of a struct is not a name")
        for odd in [Odd.trailingLineBreak, .messageÉcole, .upperCase, .empty, .messageÀvec("ann")] {
            XCTAssertEqual(tdlibConstructorName(odd), "unknown", "\(odd)")
        }
    }

    /// Never `type`: the caller has already decided that it is "other".
    func testFieldsNeverSetType() {
        for content in [contact, dice, call, story, venue, animatedEmoji, pin, .messageExpiredVideo] {
            XCTAssertNil(unmappedContentFields(content)["type"], "\(content)")
        }
    }

    // MARK: Readable fields, one kind each

    func testContactGivesNameAndUserIdButNotPhoneOrVCard() {
        let fields = unmappedContentFields(contact)
        XCTAssertEqual(fields["contact_name"] as? String, "Ann Lee")
        XCTAssertEqual(fields["contact_user_id"] as? Int64, 42)
        XCTAssertFalse(fields.values.contains { "\($0)".contains("+15550100") || "\($0)".contains("VCARD") })
    }

    func testContactWithoutAccountOrLastNameOmitsThem() {
        let fields = unmappedContentFields(.messageContact(MessageContact(contact: Contact(
            firstName: "Ann", lastName: "", phoneNumber: "", userId: 0, vcard: ""))))
        XCTAssertEqual(fields["contact_name"] as? String, "Ann")
        XCTAssertNil(fields["contact_user_id"])
    }

    func testDiceGivesEmojiAndValue() {
        let fields = unmappedContentFields(dice)
        XCTAssertEqual(fields["emoji"] as? String, "🎲")
        XCTAssertEqual(fields["value"] as? Int, 5)
    }

    /// TDLib gives 0 while the dice has no final state; like the ids, 0 is left out (#123).
    // spectra-scenario: telegram-history-export / Dice without a final state / a dice before and after it settles
    func testADiceWithoutAFinalStateHasNoValue() {
        let rolling = unmappedContentFields(.messageDice(MessageDice(
            emoji: "🎲", finalState: nil, initialState: nil, successAnimationFrameNumber: 0, value: 0)))
        XCTAssertEqual(rolling["emoji"] as? String, "🎲")
        XCTAssertNil(rolling["value"])
        XCTAssertEqual(unmappedContentFields(dice)["emoji"] as? String, "🎲")
        XCTAssertEqual(unmappedContentFields(dice)["value"] as? Int, 5)
    }

    func testCallGivesDurationVideoAndDiscardReason() {
        let fields = unmappedContentFields(call)
        XCTAssertEqual(fields["duration"] as? Int, 0)
        XCTAssertEqual(fields["is_video"] as? Bool, true)
        XCTAssertEqual(fields["discard_reason"] as? String, "callDiscardReasonMissed")
    }

    func testStoryGivesPosterAndId() {
        let fields = unmappedContentFields(story)
        XCTAssertEqual(fields["story_poster_chat_id"] as? Int64, -1001)
        XCTAssertEqual(fields["story_id"] as? Int, 7)
        XCTAssertEqual(fields["via_mention"] as? Bool, false)
    }

    func testVenueGivesTitleAddressAndCoordinates() {
        let fields = unmappedContentFields(venue)
        XCTAssertEqual(fields["title"] as? String, "Cafe")
        XCTAssertEqual(fields["address"] as? String, "1 Main St")
        XCTAssertEqual(fields["latitude"] as? Double, 25.03)
        XCTAssertEqual(fields["longitude"] as? Double, 121.56)
    }

    func testAnimatedEmojiGivesEmoji() {
        XCTAssertEqual(unmappedContentFields(animatedEmoji)["emoji"] as? String, "❤️")
    }

    func testPinGivesPinnedMessageId() {
        XCTAssertEqual(unmappedContentFields(pin)["pinned_message_id"] as? Int64, 5_242_880)
    }

    /// TDLib gives 0 when the pinned message is not known; like `contact_user_id`, 0 is left out.
    func testPinOfAnUnknownMessageOmitsTheId() {
        XCTAssertNil(unmappedContentFields(.messagePinMessage(MessagePinMessage(messageId: 0)))["pinned_message_id"])
    }

    /// A kind outside the seven says what it is and nothing more.
    func testOtherKindsGiveOnlyTheContentType() {
        let fields = unmappedContentFields(.messageExpiredPhoto)
        XCTAssertEqual(Set(fields.keys), ["content_type"])
    }

    // MARK: Through messageContentFields, which messageToDict uses (#82)

    /// `messageToDict` takes a message's content fields from `messageContentFields` since #82, so
    /// that is where an unmapped message must get `content_type` and its kind's fields.
    func testMessageContentFieldsCarryTheUnmappedFieldsWithTypeOther() {
        let fields = messageContentFields(contact)
        XCTAssertEqual(fields["type"] as? String, "other")
        XCTAssertEqual(fields["content_type"] as? String, "messageContact")
        XCTAssertEqual(fields["contact_name"] as? String, "Ann Lee")
        XCTAssertEqual(messageContentFields(venue)["title"] as? String, "Cafe")
        XCTAssertEqual(messageContentFields(.messageScreenshotTaken)["content_type"] as? String, "messageScreenshotTaken")
    }

    // spectra-scenario: telegram-history-export / Contact in the message JSON / a shared contact
    func testAContactCarriesItsNameAndIdAndNothingElse() throws {
        let data = try JSONSerialization.data(withJSONObject: messageContentFields(contact), options: [.sortedKeys])
        XCTAssertEqual(String(decoding: data, as: UTF8.self),
                       #"{"contact_name":"Ann Lee","contact_user_id":42,"content_type":"messageContact","type":"other"}"#)
    }

    // MARK: Message-level fields (#123)

    // spectra-scenario: telegram-history-export / Content field named like a message field / the message's own id stays
    func testAContentFieldNeverReplacesAMessageField() {
        let object = messageObject(["id": Int64(5), "chat_id": Int64(777)], addingContentFields: ["id": Int64(9), "title": "Cafe"])
        XCTAssertEqual(object["id"] as? Int64, 5)
        XCTAssertEqual(object["chat_id"] as? Int64, 777)
        XCTAssertEqual(object["title"] as? String, "Cafe")
    }

    /// No content uses a message-level name today: a clash would lose the content's value.
    func testNoContentFieldIsNamedLikeAMessageField() {
        let text = FormattedText(entities: [], text: "x")
        let file = File(expectedSize: 0, id: 1,
                        local: LocalFile(canBeDeleted: false, canBeDownloaded: true, downloadOffset: 0,
                                         downloadedPrefixSize: 0, downloadedSize: 0, isDownloadingActive: false,
                                         isDownloadingCompleted: false, path: ""),
                        remote: RemoteFile(id: "r", isUploadingActive: false, isUploadingCompleted: true, uniqueId: "u",
                                           uploadedSize: 1),
                        size: 1)
        let mapped: [MessageContent] = [
            .messageText(MessageText(linkPreview: nil, linkPreviewOptions: nil, text: text)),
            .messageDocument(MessageDocument(caption: text, document: Document(
                document: file, fileName: "a.pdf", mimeType: "", minithumbnail: nil, thumbnail: nil))),
            .messageVoiceNote(MessageVoiceNote(caption: text, isListened: false, voiceNote: VoiceNote(
                duration: 1, mimeType: "", speechRecognitionResult: nil, voice: file, waveform: Data()))),
            .messagePhoto(MessagePhoto(caption: text, hasSpoiler: false, isSecret: false,
                                       photo: Photo(hasStickers: false, minithumbnail: nil, sizes: []),
                                       showCaptionAboveMedia: false)),
            .messageLocation(MessageLocation(expiresIn: 0, heading: 0, livePeriod: 0,
                                             location: Location(horizontalAccuracy: 0, latitude: 1, longitude: 2),
                                             proximityAlertRadius: 0)),
            .messagePoll(MessagePoll(poll: Poll(
                closeDate: 0, id: 1, isAnonymous: true, isClosed: false, openPeriod: 0, options: [], question: text,
                recentVoterIds: [], totalVoterCount: 0, type: .pollTypeRegular(.init(allowMultipleAnswers: false))))),
        ]
        let messageLevel: Set<String> = ["id", "chat_id", "date", "sender", "is_outgoing", "sending_state", "reply_to", "file"]
        for content in mapped + [contact, dice, call, story, venue, animatedEmoji, pin, .messageUnsupported] {
            let fields = messageContentFields(content)
            XCTAssertTrue(messageLevel.isDisjoint(with: fields.keys), "\(fields.keys)")
        }
    }

    /// A mapped type keeps its own fields and gets no `content_type`.
    func testMappedContentHasNoContentType() {
        let text = MessageContent.messageText(MessageText(
            linkPreview: nil, linkPreviewOptions: nil, text: FormattedText(entities: [], text: "hi")))
        let fields = messageContentFields(text)
        XCTAssertEqual(fields["type"] as? String, "text")
        XCTAssertNil(fields["content_type"])
    }

    /// The fields serialize as JSON, as `messageToDict`'s result must.
    func testFieldsAreValidJSON() {
        for content in [contact, dice, call, story, venue, animatedEmoji, pin, .messageUnsupported] {
            XCTAssertTrue(JSONSerialization.isValidJSONObject(unmappedContentFields(content)), "\(content)")
        }
    }
}
