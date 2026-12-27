import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "Archive concurrency and partial progress" and
/// "Thread replies and lookback": a call cancelled part way through a page
/// keeps what it read, so calls that are always cancelled at the same
/// request still end, when that is past the names of the next message (or,
/// in one server process, past one more of them: `ArchiveRememberedNamesTests`).
/// Nothing is sent after a cancellation, so what is kept
/// must not need a request. Runs are at 2026-11-01 11:05 (`1793502300`).
@Suite("archive_conversation_to_markdown cancelled inside a page")
struct ArchiveCancelledPageTests {
    typealias Conversation = ThreadedConversation

    /// One call whose task is cancelled while Slack answers its request
    /// number `limit`, as a client with a fixed time limit cancels it. That
    /// request then fails, as a cancelled one does.
    static func call(_ archive: BudgetedArchive = BudgetedArchive(), cancelledAt limit: Int, _ conversation: Conversation,
                     into output: TemporaryDirectory) async throws -> ArchiveCallOutcome {
        let counter = ArchiveSavedProgressTests.CallCounter()
        return try await Task {
            try await archive.call({ call in
                guard counter.next() == limit - 1 else { return conversation.answer(call) }
                withUnsafeCurrentTask { $0?.cancel() }
                return .fail(CancellationError())
            }, into: output)
        }.value
    }

    /// Calls until one is complete and listed its whole window; at most
    /// `calls` times. No call may send a request after the cancellation.
    static func untilComplete(_ archive: BudgetedArchive = BudgetedArchive(), cancelledAt limit: Int,
                              _ conversation: Conversation, into output: TemporaryDirectory,
                              calls: Int = 60) async throws -> [ArchiveCallOutcome] {
        var outcomes: [ArchiveCallOutcome] = []
        while outcomes.count < calls {
            let outcome = try await call(archive, cancelledAt: limit, conversation, into: output)
            #expect(outcome.calls.count <= limit)
            #expect((outcome.result.isError == true) == (outcome.calls.count == limit), "\(text(outcome.result))")
            outcomes.append(outcome)
            if outcome.complete && outcome.lookbackComplete { break }
        }
        return outcomes
    }

    // spectra-scenario: slack-chat-archive / A call cancelled inside its first page / 200 threads and calls cancelled at request 191
    @Test("spec: 200 parents with one reply each and calls cancelled at the 191st request: the first keeps 187 threads, and calling again ends")
    func firstPage() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: Conversation.posts(200, newest: 1_793_502_240, replies: 1))

        let outcomes = try await Self.untilComplete(cancelledAt: 191, conversation, into: output)

        // 1 history page, 2 names and 188 threads, the last one cancelled.
        let first = try #require(outcomes.first)
        #expect(first.calls.count == 191)
        expectError(first.result, containing: ["was cancelled.", "(375 messages written) is kept, and calling the tool "
                                               + "again continues from there."])
        #expect(outcomes.count == 3)
        #expect(outcomes.last?.complete == true && outcomes.last?.lookbackComplete == true)
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == 400)
        #expect(Set(archived) == conversation.allTS)
    }

    /// The names of a thread's senders are requests too: one thread can have
    /// more of them than a cancelled call gets to look up.
    // spectra-scenario: slack-chat-archive / A call cancelled inside one thread / a thread with 40 senders and calls cancelled at request 12
    @Test("spec: a thread with 40 senders and calls cancelled at the 12th request: the replies whose sender is known are kept, each with its name")
    func insideOneThread() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100", replies: (0..<40).map {
            .init(ts: Conversation.ts(1_793_498_701 + $0), user: "U\(100 + $0)")
        })])

        let first = try await Self.call(cancelledAt: 12, conversation, into: output)

        // 1 history page, the parent's sender, 1 reply page and 8 senders.
        #expect(first.calls.count == 12)
        #expect(try BudgetedArchive.archived(output).count == 9)
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": null, "newest_reply_ts": {"1793498700.000100": "1793498708.000100"},
            "unfinished_threads": ["1793498700.000100"]
            """))
        let outcomes = try await Self.untilComplete(cancelledAt: 12, conversation, into: output)
        #expect(outcomes.last?.complete == true)
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == Set(archived).count)
        #expect(Set(archived) == conversation.allTS)
        #expect(try !output.read("T01/C01/2026-11-01.md").contains(" User U"))
    }

    /// A message is written only with every name in it, and the names a
    /// stopped call found are gone with its server process (`BudgetedArchive`
    /// starts one per call), so such calls that all end inside the lookups
    /// of one message do not get past it. The tool description says so.
    /// `ArchiveRememberedNamesTests` has the calls to one process.
    // spectra-scenario: slack-chat-archive / The server restarts between cancelled calls / a message that mentions 30 users, each call to a new process
    @Test("spec: calls to a new server each, always cancelled inside the lookups of a message with 30 mentions, keep nothing more; one that gets through them goes on")
    func insideOneMessagesNames() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        var posts = Conversation.posts(5, newest: 1_793_502_240)
        posts[1].text = (0..<30).map { "<@U\(100 + $0)>" }.joined(separator: " ")
        let conversation = Conversation(posts: posts)

        for _ in 1...3 {
            let outcome = try await Self.call(cancelledAt: 20, conversation, into: output)
            #expect(outcome.result.isError == true && outcome.calls.count == 20)
            #expect(try BudgetedArchive.archived(output) == [posts[0].ts])
        }
        // 1 history page, the sender and 30 mentioned users.
        let outcomes = try await Self.untilComplete(cancelledAt: 33, conversation, into: output)

        #expect(outcomes.last?.complete == true)
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == 5 && Set(archived) == conversation.allTS)
        let tool = try #require(SlackToolHandler.tools.first { $0.name == ArchiveToolTests.tool })
        #expect(tool.description?.contains("Calls always cancelled among the lookups of one message get no further "
                                           + "when none of them finds another name, or when each goes to a server just "
                                           + "started.") == true)
    }

    enum Shape: String, CaseIterable, CustomTestStringConvertible {
        case firstArchive, afterTS, lookbackWindow, cutThreads
        var testDescription: String { rawValue }
    }

    // spectra-scenario: slack-chat-archive / Calls always cancelled at the same request / cancelled at request 9 or 14
    @Test("spec: calls always cancelled at the same request end, with every message written once",
          arguments: Shape.allCases, [9, 14])
    func alwaysCancelled(shape: Shape, limit: Int) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let daysAgo = shape == .cutThreads ? 60 : 0
        let newest = 1_793_502_240 - 86400 * daysAgo
        // Threads of 3 reply pages; before, only the first reply was there.
        let conversation = Conversation(posts: Conversation.posts(20, newest: newest, replies: 6), repliesPage: 2)
        var archive = BudgetedArchive()
        switch shape {
        case .firstArchive: break
        case .afterTS: archive.arguments["after_ts"] = .string(Conversation.ts(newest - 86400))
        case .lookbackWindow, .cutThreads:
            let before = Conversation(posts: Conversation.posts(20, newest: newest, replies: 1))
            _ = try await BudgetedArchive().untilComplete(before.answer, into: output)
            if shape == .cutThreads {
                let parents = conversation.posts.map(\.ts).sorted()
                try ArchiveContinuationTests.preset(output, manifest: ArchiveManifestSafetyTests.manifest([
                    "newest_ts": #""\#(conversation.posts[0].ts)""#,
                    "newest_reply_ts": "{" + parents.map { parent in
                        #""\#(parent)": "\#(conversation.posts.first { $0.ts == parent }!.replies[0].ts)""#
                    }.joined(separator: ", ") + "}",
                    "unfinished_threads": "[" + parents.map { #""\#($0)""# }.joined(separator: ", ") + "]",
                ]))
            }
        }

        let outcomes = try await Self.untilComplete(archive, cancelledAt: limit, conversation, into: output)

        #expect(outcomes.count > 1)
        #expect(outcomes.last?.complete == true && outcomes.last?.lookbackComplete == true)
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == Set(archived).count)
        #expect(Set(archived) == conversation.allTS)
    }
}
