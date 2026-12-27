import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "Work remembered between calls": a thread of
/// the lookback window whose `latest_reply` says there is a reply, but whose
/// replies came back empty, is not asked for again by the calls after a
/// stopped one, so that they get to the threads behind it. Runs are at
/// 2026-11-01 11:05 (`1793502300`).
@Suite("archive_conversation_to_markdown remembers lookback threads whose replies came back empty")
struct ArchiveEmptyThreadTests {
    typealias Conversation = ThreadedConversation

    /// 30 archived messages that each got one reply since, newest first.
    static let conversation = Conversation(posts: Conversation.posts(30, newest: 1_793_502_240, replies: 1))
    static let parents = conversation.posts.map(\.ts)
    /// The 29 newest: Slack names their reply in `latest_reply` and does
    /// not return it.
    static let empty = Set(parents.prefix(29))

    /// `conversation`, returning no replies for `empty`.
    static func answer(_ conversation: Conversation = conversation,
                       withoutRepliesOf empty: Set<String>) -> MethodTransport.Responder {
        { call in
            guard call.method == "conversations.replies", let ts = call.parameters["ts"], empty.contains(ts) else {
                return conversation.answer(call)
            }
            return .body(ArchiveFake.replies([#"{"user":"U02","text":"m","ts":"\#(ts)","thread_ts":"\#(ts)"}"#]))
        }
    }

    /// An archive that holds the 30 messages and none of their replies.
    static func archived() async throws -> TemporaryDirectory {
        let output = TemporaryDirectory()
        let before = Conversation(posts: Conversation.posts(30, newest: 1_793_502_240))
        _ = try await BudgetedArchive().untilComplete(before.answer, into: output)
        return output
    }

    // spectra-scenario: slack-chat-archive / Lookback threads whose replies come back empty / 29 empty threads and calls cancelled at request 20
    @Test("spec: 29 empty threads and calls cancelled at the 20th request: the second call gets to the reply in the oldest thread")
    func twentyNineEmptyThreads() async throws {
        let output = try await Self.archived()
        defer { output.remove() }
        let server = try await RunningServer()
        let slack = Self.answer(withoutRepliesOf: Self.empty)

        let outcomes = await server.untilComplete(stoppedAt: 20, into: output, slack)

        // 1 history page and 19 threads, the last one cancelled; then the other 11 and the real one.
        #expect(outcomes.map(\.threads) == [Array(Self.parents.prefix(19)), Array(Self.parents.dropFirst(18))])
        #expect(outcomes.last?.complete == true && outcomes.last?.lookbackComplete == true)
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == 31)
        #expect(archived.contains(Self.conversation.posts[29].replies[0].ts))
        // No bookmark for a thread whose reply was not returned.
        #expect(try ArchiveManifestTests.manifest(output)["newest_reply_ts"] as? [String: String]
            == [Self.parents[29]: Self.conversation.posts[29].replies[0].ts])
    }

    // spectra-scenario: slack-chat-archive / An empty thread gets its reply later / the same latest_reply after a call that ended normally
    @Test("spec: a reply Slack returns later under the same latest_reply is read by the first call after one that ended normally")
    func sameLatestReplyLater() async throws {
        let output = try await Self.archived()
        defer { output.remove() }
        let server = try await RunningServer()
        _ = await server.untilComplete(stoppedAt: 20, into: output, Self.answer(withoutRepliesOf: Self.empty))

        let next = await server.archive(into: output, Self.answer(withoutRepliesOf: []))

        #expect(next.threads == Array(Self.parents.prefix(29)))
        #expect(try Set(BudgetedArchive.archived(output)) == Self.conversation.allTS)
    }

    // spectra-scenario: slack-chat-archive / An empty thread gets its reply later / another reply before a call ended normally
    @Test("spec: a thread with a newer latest_reply is asked for again although no call has ended normally")
    func newerLatestReply() async throws {
        let output = try await Self.archived()
        defer { output.remove() }
        let server = try await RunningServer()
        _ = await server.archive(stoppedAt: 20, into: output, Self.answer(withoutRepliesOf: Self.empty))
        var later = Self.conversation
        later.posts[4].replies.append(.init(ts: "1793502290.000100", user: "U03", text: "r"))

        let second = await server.archive(into: output, Self.answer(later, withoutRepliesOf: []))

        #expect(second.threads == [Self.parents[4]] + Self.parents.dropFirst(18))
        #expect(try Set(BudgetedArchive.archived(output)).isSuperset(of: later.posts[4].replies.map(\.ts)))
    }

    // spectra-scenario: slack-chat-archive / An empty thread gets its reply later / the newer reply is deleted before it was read
    @Test("spec: a thread asked for again under a newer latest_reply, in a call stopped there, is asked for again also when latest_reply goes back")
    func latestReplyGoesBack() async throws {
        let output = try await Self.archived()
        defer { output.remove() }
        let server = try await RunningServer()
        _ = await server.archive(stoppedAt: 20, into: output, Self.answer(withoutRepliesOf: Self.empty))
        var newer = Self.conversation
        newer.posts[0].replies.append(.init(ts: "1793502290.000100", user: "U03", text: "r"))
        let stopped = await server.archive(stoppedAt: 2, into: output, newer.answer)
        #expect(stopped.threads == [Self.parents[0]])

        let third = await server.archive(into: output, Self.answer(withoutRepliesOf: []))

        #expect(third.threads == [Self.parents[0]] + Self.parents.dropFirst(18))
    }

    // spectra-scenario: slack-chat-archive / An empty thread gets its reply later / a restarted server
    @Test("spec: a restarted server asks for every such thread again")
    func restart() async throws {
        let output = try await Self.archived()
        defer { output.remove() }
        _ = await (try RunningServer()).archive(stoppedAt: 20, into: output, Self.answer(withoutRepliesOf: Self.empty))

        let second = await (try RunningServer()).archive(into: output, Self.answer(withoutRepliesOf: []))

        #expect(second.threads == Self.parents)
        #expect(try Set(BudgetedArchive.archived(output)) == Self.conversation.allTS)
    }

    /// The loss the specification accepts, so that changing it is noticed:
    /// the empty answer is remembered while every call fails, and by the
    /// time one ends normally the parent has left the lookback window.
    // spectra-scenario: slack-chat-archive / An empty thread leaves the lookback window while calls fail / a reply returned only after the window has passed
    @Test("spec: an empty thread that leaves the lookback window before a call ends normally is not asked for again, until a call looks further back")
    func leavesTheWindow() async throws {
        let output = try await Self.archived()
        defer { output.remove() }
        var server = try await RunningServer()
        _ = await server.archive(stoppedAt: 20, into: output, Self.answer(withoutRepliesOf: Self.empty))
        let slack = Self.answer(withoutRepliesOf: [])
        // Still inside the window: remembered, and stopped again.
        server.handler = ArchiveManifestTests.at(ArchiveManifestTests.firstRun + 29 * 86_400, server.handler)
        let inside = await server.archive(stoppedAt: 2, into: output, slack)
        #expect(inside.threads == [Self.parents[18]])

        server.handler = ArchiveManifestTests.at(ArchiveManifestTests.firstRun + 31 * 86_400, server.handler)
        let outside = await server.archive(into: output, slack)

        #expect(outside.complete && outside.threads.isEmpty)
        // Not for good: no bookmark moved, so a longer window still finds it.
        let longer = await server.archive(["thread_lookback_days": .int(60)], into: output, slack)
        #expect(longer.threads == Self.parents)
        #expect(try Set(BudgetedArchive.archived(output)) == Self.conversation.allTS)
    }

    // spectra-scenario: slack-chat-archive / An empty thread leaves the lookback window while calls fail / the next call already looks further back
    @Test("spec: a call that looks further back while the empty answers are still remembered leaves those threads to the next one")
    func looksFurtherBackAtOnce() async throws {
        let output = try await Self.archived()
        defer { output.remove() }
        var server = try await RunningServer()
        _ = await server.archive(stoppedAt: 20, into: output, Self.answer(withoutRepliesOf: Self.empty))
        server.handler = ArchiveManifestTests.at(ArchiveManifestTests.firstRun + 31 * 86_400, server.handler)
        let slack = Self.answer(withoutRepliesOf: [])

        let first = await server.archive(["thread_lookback_days": .int(60)], into: output, slack)
        let second = await server.archive(["thread_lookback_days": .int(60)], into: output, slack)

        #expect(first.complete && first.threads == Array(Self.parents.dropFirst(18)))
        #expect(second.threads == Array(Self.parents.prefix(18)))
        #expect(try Set(BudgetedArchive.archived(output)) == Self.conversation.allTS)
    }
}
