import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-mcp-tools, "Conversation read tools": `limit` and `oldest`
/// of `get_thread_replies`.
@Suite("get_thread_replies limit and oldest")
struct ThreadPagingTests {
    static let parentTS = "1730000300.000300"
    static let replies = ["1730000310.000310", "1730000320.000320", "1730000330.000330"]

    /// How Slack treats the parent. Its documentation says neither whether
    /// the parent counts in `limit` nor whether it comes back with `oldest`,
    /// so the tool must read a thread the same way in every combination.
    struct ParentHandling: Sendable, CustomTestStringConvertible {
        let counted: Bool
        let repeated: Bool
        var testDescription: String {
            "parent \(counted ? "counted" : "not counted") in Slack's limit, \(repeated ? "repeated" : "left out") with oldest"
        }

        static let all = [true, false].flatMap { counted in
            [true, false].map { ParentHandling(counted: counted, repeated: $0) }
        }
    }

    /// One thread served as `handling` says, honouring `limit` and `oldest`
    /// (exclusive, Slack's default).
    static func slack(_ handling: ParentHandling, replies: [String] = replies) -> MethodTransport {
        MethodTransport { call in
            guard call.method == "conversations.replies", call.parameters["cursor"] == nil else {
                return .body(Fake.slackError("no_scripted_answer"))
            }
            let oldest = call.parameters["oldest"]
            let sendsParent = oldest == nil || handling.repeated
            let limit = (Int(call.parameters["limit"] ?? "") ?? 0) - (sendsParent && handling.counted ? 1 : 0)
            let after = replies.filter { ts in oldest.map { SlackDayFile.precedes($0, ts) } ?? true }
            let page = (sendsParent ? [parentTS] : []) + after.prefix(limit)
            let more = after.count > limit
            let messages = page.map { #"{"user":"U02","text":"m","ts":"\#($0)","thread_ts":"\#(parentTS)"}"# }
            let metadata = more ? #","response_metadata":{"next_cursor":"next"}"# : ""
            return .body(#"{"ok":true,"messages":[\#(messages.joined(separator: ","))],"has_more":\#(more)\#(metadata)}"#)
        }
    }

    /// One call: the ts it returned, and its `has_more`.
    static func read(_ handler: SlackToolHandler, _ extra: [String: Value] = [:]) async throws
        -> (messages: [String], hasMore: Bool) {
        let result = await handler.callTool(name: "get_thread_replies", arguments: [
            "conversation_id": .string("C01"), "thread_ts": .string(parentTS),
        ].merging(extra) { $1 })
        try #require(result.isError == false, "\(text(result))")
        let answer = try #require(try json(result) as? [String: Any])
        let messages = try #require(answer["messages"] as? [[String: Any]])
        return (messages.compactMap { $0["ts"] as? String }, try #require(answer["has_more"] as? Bool))
    }

    // spectra-scenario: slack-mcp-tools / A thread is read in parts / three replies with a limit of 1
    @Test("spec: limit 1 walks a thread of three replies to its end, each reply once, the parent only first",
          arguments: ParentHandling.all)
    func walk(handling: ParentHandling) async throws {
        let transport = Self.slack(handling)
        let (handler, _) = try await readHandler(transport)

        let first = try await Self.read(handler, ["limit": .int(1)])
        let second = try await Self.read(handler, ["limit": .int(1), "oldest": .string(Self.replies[0])])
        let third = try await Self.read(handler, ["limit": .int(1), "oldest": .string(Self.replies[1])])

        #expect(first.messages == [Self.parentTS, Self.replies[0]])
        #expect(second.messages == [Self.replies[1]])
        #expect(third.messages == [Self.replies[2]])
        #expect([first.hasMore, second.hasMore, third.hasMore] == [true, true, false])
        #expect(transport.calls.map(\.parameters) == [
            ["channel": "C01", "ts": Self.parentTS, "limit": "2"],
            ["channel": "C01", "ts": Self.parentTS, "limit": "2", "oldest": Self.replies[0]],
            ["channel": "C01", "ts": Self.parentTS, "limit": "2", "oldest": Self.replies[1]],
        ])
    }

    @Test("without limit, 200 replies come back in one request, and has_more says when there are more",
          arguments: [(200, false), (201, true)], ParentHandling.all)
    func defaultLimit(thread: (replies: Int, more: Bool), handling: ParentHandling) async throws {
        let replies = (1...thread.replies).map { "\(1_730_000_300 + $0).000100" }
        let transport = Self.slack(handling, replies: replies)
        let (handler, _) = try await readHandler(transport)

        let answer = try await Self.read(handler)

        #expect(answer.messages == [Self.parentTS] + replies.prefix(200))
        #expect(answer.hasMore == thread.more)
        #expect(transport.calls.map(\.parameters) == [["channel": "C01", "ts": Self.parentTS, "limit": "201"]])
    }

    /// Slack may answer with fewer messages than asked for and a cursor. A
    /// page of only the parent would otherwise return nothing after
    /// `oldest`, and the caller could not move on.
    @Test("a page shorter than asked for is followed by its cursor until limit is reached, and no further")
    func shortPages() async throws {
        let transport = MethodTransport { call in
            let page = Int(call.parameters["cursor"] ?? "0") ?? 0
            guard page <= Self.replies.count else { return .body(Fake.slackError("no_scripted_answer")) }
            let reply = page == 0 ? "" : #",{"text":"m","ts":"\#(Self.replies[page - 1])","thread_ts":"\#(Self.parentTS)"}"#
            return .body(#"{"ok":true,"messages":[{"text":"q","ts":"\#(Self.parentTS)","thread_ts":"\#(Self.parentTS)"}\#(reply)],"#
                         + #""has_more":true,"response_metadata":{"next_cursor":"\#(page + 1)"}}"#)
        }
        let (handler, _) = try await readHandler(transport)

        let answer = try await Self.read(handler, ["limit": .int(1), "oldest": .string(Self.parentTS)])

        #expect(answer.messages == [Self.replies[0]])
        #expect(answer.hasMore)
        #expect(transport.calls.map { $0.parameters["cursor"] } == [nil, "1"])
    }

    /// `thread_ts` may also name a reply; the parent is recognized by its
    /// own `thread_ts`, so that reply is not taken for it.
    @Test("with a reply's ts as thread_ts, oldest leaves out the parent, not that reply")
    func threadTSOfAReply() async throws {
        let transport = Self.slack(ParentHandling(counted: false, repeated: true))
        let (handler, _) = try await readHandler(transport)

        let answer = try await Self.read(handler, ["thread_ts": .string(Self.replies[1]), "oldest": .string(Self.replies[0])])

        #expect(answer.messages == [Self.replies[1], Self.replies[2]])
    }

    @Test("oldest after the last reply returns no message and has_more false")
    func nothingNewer() async throws {
        let (handler, _) = try await readHandler(Self.slack(ParentHandling(counted: true, repeated: true)))

        let answer = try await Self.read(handler, ["oldest": .string(Self.replies[2])])

        #expect(answer.messages.isEmpty)
        #expect(!answer.hasMore)
    }

    @Test("null limit and oldest mean omitted")
    func nullArguments() async throws {
        let transport = Self.slack(ParentHandling(counted: false, repeated: true))
        let (handler, _) = try await readHandler(transport)

        let answer = try await Self.read(handler, ["limit": .null, "oldest": .null])

        #expect(answer.messages == [Self.parentTS] + Self.replies)
        #expect(transport.calls.map { $0.parameters["limit"] } == ["201"])
    }
}
