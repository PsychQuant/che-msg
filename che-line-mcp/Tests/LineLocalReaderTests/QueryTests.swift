import Foundation
import Testing
@testable import LineLocalReader

let taipei = TimeZone(identifier: "Asia/Taipei")!
let tokyo = TimeZone(identifier: "Asia/Tokyo")!
let anchor = ISO8601DateFormatter().date(from: "2026-12-10T00:00:00+08:00")!

func sampleAccount(_ id: String = "a1", revision: String = "r1", timeZone: TimeZone? = taipei,
                   messages: [Message]? = nil, undecodable: Int = 0) -> AccountSnapshot {
    let contact = Person("u1", "Friend " + id)
    let profile = Person("u2", "Member " + id)
    let rows = messages ?? [
        Message("before", at: anchor.addingTimeInterval(-1), order: 0, text: "early"),
        Message("m1", at: anchor, order: 1, text: "集合 Go + " + id),
        Message("m2", at: anchor, order: 2, text: "集合 Go + " + id),
        Message("last", at: anchor.addingTimeInterval(86399), order: 3, text: "late"),
        Message("next", at: anchor.addingTimeInterval(86400), order: 4, text: "next"),
    ]
    let chat = Chat("c7", title: "Study", type: "group", messages: rows, members: [profile],
                    undecodable: undecodable)
    return AccountSnapshot(id, revision: revision, timeZone: timeZone,
        chats: [Chat("c8", title: "Study", messages: []), chat],
        me: Person(id, "Self " + id), profiles: [profile, contact], contacts: [contact])
}

extension Page {
    var ids: [String] {
        items.map {
            switch $0 {
            case let .message(m): return m.messageID
            case let .chat(c): return c.chatID
            case let .person(p): return p.userID ?? "unknown"
            }
        }
    }
}

struct QueryTests {
    // spectra-scenario: line-path0-reader / Keep chats and identities separate
    // spectra-scenario: line-path0-reader / Keep chats and identities separate / Two accounts
    @Test func twoAccounts() throws {
        let q = QuerySession(), sources = [sampleAccount(), sampleAccount("a2")]
        #expect(throws: ReadFailure("account_required")) {
            try q.read(Query(.chat, chatID: "c7"), from: sources)
        }
        #expect(throws: ReadFailure("account_not_found")) {
            try q.read(Query(.chats, accountID: "a3"), from: sources)
        }
        let selected = try q.read(Query(.history, accountID: "a2", chatID: "c7"), from: sources)
        #expect(selected.accountID == "a2")
        let text = String(decoding: try lineJSON(selected), as: UTF8.self)
        #expect(!text.contains("Go + a1"))
        #expect(text.contains("Go + a2"))
        #expect(try q.read(Query(.chats, accountID: "a1"), from: sources).ids == ["c7", "c8"])
        #expect(try q.read(Query(.chatSearch, accountID: "a1", query: "stu"), from: sources).ids == ["c7", "c8"])
        #expect(try q.read(Query(.chat, accountID: "a1", chatID: "c8"), from: sources).ids == ["c8"])
        #expect(try q.read(Query(.me, accountID: "a1"), from: sources).ids == ["a1"])
        #expect(try q.read(Query(.user, accountID: "a2", userID: "u2"), from: sources).ids == ["u2"])
        #expect(try q.read(Query(.contacts, accountID: "a2"), from: sources).ids == ["u1"])
        #expect(try q.read(Query(.members, accountID: "a2", chatID: "c7"), from: sources).ids == ["u2"])
        #expect(throws: ReadFailure("membership_unavailable")) {
            try q.read(Query(.members, accountID: "a2", chatID: "c8"), from: sources)
        }
        let preview = try q.read(Query(.chats, accountID: "a1"), from: sources)
        #expect(!String(decoding: try lineJSON(preview), as: UTF8.self).contains("集合"))
    }

    // spectra-scenario: line-path0-reader / Page over messages and apply date bounds
    // spectra-scenario: line-path0-reader / Page over messages and apply date bounds / Same-second messages
    @Test func sameSecondMessages() throws {
        let q = QuerySession()
        let account = sampleAccount(messages: [
            Message("m1", at: anchor, order: 1, text: "same"),
            Message("m2", at: anchor, order: 2, text: "same"),
        ])
        var request = Query(.history, chatID: "c7", limit: 1)
        let first = try q.read(request, from: [account])
        #expect(first.ids == ["m2"])
        let token = try #require(first.nextCursor)
        request.cursor = token
        let last = try q.read(request, from: [account])
        #expect(last.ids == ["m1"])
        #expect(last.nextCursor == nil)
        #expect(throws: ReadFailure("source_changed")) {
            try q.read(request, from: [sampleAccount(revision: "r2")])
        }
        #expect(throws: ReadFailure("invalid_cursor")) {
            try QuerySession().read(request, from: [account])
        }
        request.chatID = "c8"
        #expect(throws: ReadFailure("invalid_cursor")) { try q.read(request, from: [account]) }
    }

    @Test func exclusiveAnchorSurvivesContinuation() throws {
        let q = QuerySession(), sources = [sampleAccount()]
        let first = try q.read(Query(.history, chatID: "c7", from: "last", limit: 1), from: sources)
        #expect(first.ids == ["m2"])
        let cursor = try #require(first.nextCursor)
        let rest = try q.read(Query(.history, chatID: "c7", cursor: cursor, limit: 1), from: sources)
        #expect(rest.ids == ["m1"])
        #expect(throws: ReadFailure("invalid_arguments")) {
            try q.read(Query(.history, chatID: "c7", from: "m2", cursor: cursor), from: sources)
        }
        #expect(throws: ReadFailure("message_not_found")) {
            try q.read(Query(.history, chatID: "c7", from: "absent"), from: sources)
        }
        #expect(throws: ReadFailure("invalid_cursor")) {
            try q.read(Query(.history, chatID: "c7", until: "2026-12-10", cursor: cursor), from: sources)
        }
    }

    @Test func datesLiteralSearchAndLimits() throws {
        let q = QuerySession(), sources = [sampleAccount()]
        let day = "2026-12-10"
        let h = try q.read(Query(.history, chatID: "c7", since: day, until: day, limit: 1, maxMessages: 10_000), from: sources)
        #expect(h.ids == ["last", "m2", "m1"])
        #expect(h.nextCursor == nil)
        let result = try q.read(Query(.search, chatID: "c7", query: "go +", since: day, until: day), from: sources)
        #expect(result.ids == ["m2", "m1"])
        #expect(try q.read(Query(.history, chatID: "c7", limit: 10_000, maxMessages: 1), from: sources).ids == ["next"])
        let noHit = try q.read(Query(.search, chatID: "c7", query: "absent"), from: sources)
        #expect(noHit.ids.isEmpty && !noHit.partial && noHit.nextCursor == nil)
        for invalid in [
            Query(.history, chatID: "c7", since: "2026-02-29"),
            Query(.history, chatID: "c7", until: "2026-2-01"),
            Query(.history, chatID: "c7", since: day, until: "2026-12-09"),
            Query(.search, chatID: "c7", query: " \t"),
            Query(.chats, limit: 0), Query(.chats, limit: 10_001),
            Query(.history, chatID: "c7", maxMessages: 0),
            Query(.history, chatID: "c7", maxMessages: 10_001),
        ] {
            #expect(throws: ReadFailure("invalid_arguments")) { try q.read(invalid, from: sources) }
        }
        #expect(throws: ReadFailure("timezone_unknown")) {
            try q.read(Query(.history, chatID: "c7", since: day), from: [sampleAccount(timeZone: nil)])
        }
    }

    // spectra-scenario: line-path0-reader / Preserve local gaps
    // spectra-scenario: line-path0-reader / Preserve local gaps / Missing body
    @Test func missingBody() throws {
        let q = QuerySession()
        let sources = [sampleAccount(messages: [Message("m3", at: anchor, order: 3, text: nil)])]
        let search = try q.read(Query(.search, chatID: "c7", query: "x"), from: sources)
        #expect(search.partial && search.skippedCount == 1 && search.ids.isEmpty)
        let history = try q.read(Query(.history, chatID: "c7"), from: sources)
        #expect(history.ids == ["m3"] && history.partial)
        let json = try #require(try JSONSerialization.jsonObject(with: lineJSON(history)) as? [String: Any])
        #expect(json["sync_state"] as? String == "unknown")
        #expect(json["account_id"] as? String == "a1")
        #expect(json["partial"] as? Bool == true)
        #expect(json["next_cursor"] is NSNull)
        let row = try #require((json["items"] as? [[String: Any]])?.first)
        #expect(row["text"] is NSNull && row["is_outgoing"] is NSNull)
        #expect(row["missing_reason"] as? String == "body_not_cached")
        #expect((row["sender"] as? [String: Any])?["user_id"] is NSNull)
        let malformed = try q.read(Query(.history, chatID: "c7"), from: [sampleAccount(messages: [], undecodable: 2)])
        #expect(malformed.partial && malformed.skippedCount == 2)
    }

    @Test func calendarDayIsNotAlways24Hours() throws {
        let timeZone = try #require(TimeZone(identifier: "America/New_York"))
        let day = try CalendarBounds("2026-11-01", "2026-11-01", timeZone: timeZone)
        let start = try #require(day.start)
        let end = try #require(day.endExclusive)
        #expect(end.timeIntervalSince(start) == 25 * 3600)
        #expect(day.includes(start) && day.includes(end.addingTimeInterval(-0.25)))
        #expect(!day.includes(end))
    }

    @Test func neverInferIdentityOrMembership() throws {
        let q = QuerySession()
        let empty = AccountSnapshot("a1", revision: "r1", timeZone: nil, chats: [])
        #expect(throws: ReadFailure("identity_unavailable")) { try q.read(Query(.me), from: [empty]) }
        #expect(throws: ReadFailure("contacts_unavailable")) { try q.read(Query(.contacts), from: [empty]) }
        #expect(throws: ReadFailure("identity_ambiguous")) {
            try q.read(Query(.chats, accountID: "a1"), from: [empty, empty])
        }
        let m = Message("m1", at: anchor, order: 3, text: nil)
        #expect(throws: ReadFailure("identity_ambiguous")) {
            try q.read(Query(.history, chatID: "c7"), from: [sampleAccount(messages: [m, m])])
        }
    }

    @Test func expiredAndCrossAccountCursorsAreRejected() throws {
        let q = QuerySession(), sources = [sampleAccount(), sampleAccount("a2")]
        let request = Query(.chats, accountID: "a1", limit: 1)
        let first = try q.read(request, from: sources)
        let token = try #require(first.nextCursor)
        #expect(throws: ReadFailure("invalid_cursor")) {
            try q.read(Query(.chats, accountID: "a2", cursor: token, limit: 1), from: sources)
        }
        for _ in 0..<128 { _ = try q.read(request, from: sources) }
        #expect(throws: ReadFailure("invalid_cursor")) {
            try q.read(Query(.chats, accountID: "a1", cursor: token, limit: 1), from: sources)
        }
    }
}
