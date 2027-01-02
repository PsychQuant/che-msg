import Foundation

/// Created by a source reader. Display names alone never establish identity.
/// Text exports have no verified user ID.
package struct Person: Encodable, Sendable, Equatable {
    package let userID: String?
    package let displayName: String?

    package init(_ id: String?, _ name: String?) {
        userID = id
        displayName = name
    }

    enum CodingKeys: String, CodingKey { case userID = "user_id", displayName = "display_name" }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(userID, forKey: .userID)
        try c.encode(displayName, forKey: .displayName)
    }
}

/// The source attaches data only after verifying message ownership.
/// Thumbnails and incomplete bytes cannot enter the export path.
package enum LocalMedia: Sendable {
    case missing, thumbnail, complete(Data)
}

package struct Message: Encodable, Sendable {
    package let messageID: String
    package let sentAt: Date
    package let order: Int
    package let sender: Person
    package let isOutgoing: Bool?
    package let type: String
    package let text: String?
    package let media: LocalMedia?
    // Background observations use capture time for local sorting. It
    // must never be presented as a client-provided send timestamp.
    package let observationOnly: Bool
    package let displayedMinute: Int?
    /// The time zone of the Mac when LINE displayed `displayedMinute`.
    package let displayedZone: String?

    package init(_ id: String, at date: Date, order: Int, text: String?, type: String = "text",
                 sender: Person = Person(nil, nil), isOutgoing: Bool? = nil, media: LocalMedia? = nil,
                 observationOnly: Bool = false, displayedMinute: Int? = nil, displayedZone: String? = nil) {
        self.messageID = id
        self.sentAt = date
        self.order = order
        self.sender = sender
        self.isOutgoing = isOutgoing
        self.type = type
        self.text = text
        self.media = media
        self.observationOnly = observationOnly
        self.displayedMinute = displayedMinute
        self.displayedZone = displayedZone
    }

    enum CodingKeys: String, CodingKey {
        case messageID = "message_id", sentAt = "sent_at", sender, isOutgoing = "is_outgoing"
        case type, text, missingReason = "missing_reason", observedAt = "observed_at", displayedTime = "displayed_time"
        case displayedTimezone = "displayed_timezone"
    }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(messageID, forKey: .messageID)
        if observationOnly {
            try c.encodeNil(forKey: .sentAt)
            try c.encode(sentAt, forKey: .observedAt)
            if let displayedMinute {
                try c.encode(String(format: "%02d:%02d", displayedMinute / 60, displayedMinute % 60),
                             forKey: .displayedTime)
                try c.encodeIfPresent(displayedZone, forKey: .displayedTimezone)
            }
        } else { try c.encode(sentAt, forKey: .sentAt) }
        try c.encode(sender, forKey: .sender)
        try c.encode(isOutgoing, forKey: .isOutgoing)
        try c.encode(type, forKey: .type)
        try c.encode(text, forKey: .text)
        if bodyMissing { try c.encode("body_not_cached", forKey: .missingReason) }
    }

    var bodyMissing: Bool { type == "text" && text == nil }
    static func earlier(_ a: Self, _ b: Self) -> Bool {
        (a.sentAt, a.order, a.messageID) < (b.sentAt, b.order, b.messageID)
    }
}

package struct Chat: Encodable, Sendable {
    package let chatID: String
    package let title: String?
    package let type: String
    package let messages: [Message]
    package let members: [Person]?
    package let undecodable: Int
    package let senderUnavailable: Bool

    package init(_ id: String, title: String?, type: String = "unknown", messages: [Message],
                 members: [Person]? = nil, undecodable: Int = 0, senderUnavailable: Bool = false) {
        chatID = id
        self.title = title
        self.type = type
        self.messages = messages.sorted { Message.earlier($1, $0) }
        self.members = members
        self.undecodable = undecodable
        self.senderUnavailable = senderUnavailable
    }

    enum CodingKeys: String, CodingKey {
        case chatID = "chat_id", title, type, newestCachedAt = "newest_cached_at"
    }

    package func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(chatID, forKey: .chatID)
        try c.encode(title, forKey: .title)
        try c.encode(type, forKey: .type)
        try c.encode(messages.first?.sentAt, forKey: .newestCachedAt)
    }
}

package struct AccountSnapshot: Sendable {
    package enum Origin: Sendable {
        case native, exportFile, background
        package var path: String {
            switch self {
            case .native: "path0"
            case .exportFile: "export-file"
            case .background: "background-file"
            }
        }
        package var source: String {
            switch self {
            case .native: "local-cache"
            case .exportFile: "line-export"
            case .background: "line-background"
            }
        }
    }
    package let origin: Origin
    package let accountID: String
    /// The source MUST change this value whenever data, scope or ordering changes.
    package let revision: String
    package let timeZone: TimeZone?
    package let chats: [Chat]
    package let me: Person?
    package let profiles: [Person]
    package let contacts: [Person]?

    package init(_ id: String, revision: String, timeZone: TimeZone?, chats: [Chat],
                 me: Person? = nil, profiles: [Person] = [], contacts: [Person]? = nil,
                 origin: Origin = .native) {
        self.origin = origin
        accountID = id
        self.revision = revision
        self.timeZone = timeZone
        self.chats = chats
        self.me = me
        self.profiles = profiles
        self.contacts = contacts
    }
}

package struct ReadFailure: Error, Equatable, Sendable {
    package let reason: String
    package init(_ reason: String) { self.reason = reason }
}

package func lineJSON<T: Encodable>(_ object: T) throws -> Data {
    let encoder = JSONEncoder()
    encoder.dateEncodingStrategy = .iso8601
    encoder.keyEncodingStrategy = .convertToSnakeCase
    encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
    return try encoder.encode(object)
}
