import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "Archive concurrency and partial progress":
/// the manifest records where a walk stands after every page merged, so
/// whatever ends the call, the next one goes on from there. Runs are at
/// 2026-11-01 11:05 (`1793502300`).
@Suite("archive_conversation_to_markdown saved progress")
struct ArchiveSavedProgressTests {
    typealias Conversation = ThreadedConversation
    static let lookback0 = ArchivePartialProgressTests.lookback0
    static let kept = "What this call archived before that (1 message written) is kept, and calling the tool again "
        + "continues from there."

    enum Ending: String, CaseIterable, CustomTestStringConvertible {
        case network, cancelled, sessionInvalid, otherSlackError
        var testDescription: String { rawValue }

        var answer: ScriptedAnswer {
            switch self {
            case .network: return .fail(EchoingTransportError(text: "the network went away"))
            case .cancelled: return .fail(CancellationError())
            case .sessionInvalid: return .body(Fake.slackError("invalid_auth"))
            case .otherSlackError: return .body(Fake.slackError("internal_error"))
            }
        }

        var phrase: String {
            switch self {
            case .network: return "the network went away"
            case .cancelled: return "was cancelled."
            case .sessionInvalid: return "invalid_auth"
            case .otherSlackError: return "internal_error"
            }
        }
    }

    // spectra-scenario: slack-chat-archive / An error after the first page / four errors on page 2
    @Test("spec: an error on page 2 is an error result that says what is kept; the next call asks only below page 1",
          arguments: Ending.allCases)
    func errorOnSecondPage(ending: Ending) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100"), .init(ts: "1793494800.000100")],
                                        historyPage: 1)

        let failed = try await BudgetedArchive(arguments: Self.lookback0).call({ call in
            call.parameters["cursor"] == nil ? conversation.answer(call) : ending.answer
        }, into: output)

        expectError(failed.result, containing: ["T01 alpha", ending.phrase, Self.kept])
        #expect(try ArchiveManifestTests.manifest(output) == ArchiveManifestTests.expected("""
            {"format": "che-slack-mcp archive manifest", "version": 1, "team_id": "T01", "conversation_id": "C01",
             "newest_ts": null, "newest_reply_ts": {},
             "continuation": {"top_ts": "1793498700.000100", "below_ts": "1793498700.000100"},
             "last_run": {"at": "2026-11-01T11:05:00+08:00", "top_level_messages": 1, "thread_replies": 0,
                          "new_messages": 1}}
            """))
        #expect(!ArchiveLockProbe.isLocked(ArchiveConcurrencyTests.conversationDir(output)))

        let next = try await BudgetedArchive(arguments: Self.lookback0).call(conversation.answer, into: output)

        #expect(next.calls.first?.parameters == ["channel": "C01", "limit": "200", "latest": "1793498700.000100"])
        #expect(next.fields["new_messages"] as? Int == 1, "\(next.fields)")
        #expect(try BudgetedArchive.archived(output) == ["1793494800.000100", "1793498700.000100"])
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": "1793498700.000100", "newest_reply_ts": {}
            """))
    }

    /// A file that cannot be used ends the call as Slack's errors do: its
    /// message also says what is kept and that the next call goes on.
    // spectra-scenario: slack-chat-archive / A day file cannot be used after the first page / two day files that cannot be used
    @Test("spec: a day file that cannot be used on page 2 says what is kept; once it is moved the next call goes on",
          arguments: [true, false])
    func fileErrorOnSecondPage(isDirectory: Bool) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100"), .init(ts: "1793412300.000100")],
                                        historyPage: 1)
        let file = output.url.appendingPathComponent("T01/C01/2026-10-31.md")

        let failed = try await BudgetedArchive(arguments: Self.lookback0).call({ call in
            // Made during the run, after the check before it.
            if call.parameters["cursor"] != nil {
                if isDirectory {
                    try? FileManager.default.createDirectory(at: file, withIntermediateDirectories: false)
                } else {
                    try? Data([0x2D, 0xFF, 0xFE]).write(to: file)
                }
            }
            return conversation.answer(call)
        }, into: output)

        expectError(failed.result, containing: ["2026-10-31.md", Self.kept])
        try FileManager.default.removeItem(at: file)
        let next = try await BudgetedArchive(arguments: Self.lookback0).call(conversation.answer, into: output)
        #expect(next.calls.first?.parameters["latest"] == "1793498700.000100")
        #expect(try Set(BudgetedArchive.archived(output)) == conversation.allTS)
    }

    /// The days of a page are written oldest first, and the page is recorded
    /// once all of them are: a file error between them keeps the days before
    /// it, but the page is read again. The tool description says so.
    // spectra-scenario: slack-chat-archive / A day file cannot be used inside the first page / the newest of three days cannot be written
    @Test("spec: a day file that cannot be written keeps the days before it and records nothing; the next call reads the page again")
    func fileErrorInsideFirstPage() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: ["1793498700.000100", "1793412300.000100", "1793325900.000100"]
            .map { .init(ts: $0) })
        let file = output.url.appendingPathComponent("T01/C01/2026-11-01.md")

        let failed = try await BudgetedArchive(arguments: Self.lookback0).call({ call in
            if call.method == "users.info" {
                try? FileManager.default.createDirectory(at: file, withIntermediateDirectories: true)
            }
            return conversation.answer(call)
        }, into: output)

        expectError(failed.result, containing: ["2026-11-01.md", "(2 messages written) is kept, and calling the tool "
                                                + "again reads the same range again and leaves it as it is."])
        #expect(!FileManager.default.fileExists(atPath: output.url.appendingPathComponent("T01/C01/manifest.json").path))
        try FileManager.default.removeItem(at: file)
        let next = try await BudgetedArchive(arguments: Self.lookback0).call(conversation.answer, into: output)
        #expect(next.complete && next.fields["new_messages"] as? Int == 1, "\(next.fields)")
        #expect(try Set(BudgetedArchive.archived(output)) == conversation.allTS)
        let tool = try #require(SlackToolHandler.tools.first { $0.name == ArchiveToolTests.tool })
        #expect(tool.description?.contains("A file that cannot be read or written is an error result too: what was "
                                           + "written stays, but messages read and not recorded yet are read again") == true)
    }

    /// The manifest cannot be written at all: the messages are kept, and
    /// nothing says where to go on from.
    @Test("a manifest that cannot be written says how many messages are kept")
    func manifestCannotBeWritten() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100")])

        let failed = try await BudgetedArchive(arguments: Self.lookback0).call({ call in
            if call.method == "users.info" {
                try? FileManager.default.createDirectory(at: output.url.appendingPathComponent("T01/C01/manifest.json"),
                                                         withIntermediateDirectories: true)
            }
            return conversation.answer(call)
        }, into: output)

        expectError(failed.result, containing: ["manifest", "(1 message written) is kept, and calling the tool again "
                                                + "reads the same range again and leaves it as it is."])
    }

    /// Replies fetched for the lookback window are recorded once written,
    /// so an error on the next page leaves only the threads not read yet to
    /// the next call.
    @Test("an error inside the lookback window keeps the replies written before it recorded; the next call reads only the rest")
    func errorInsideWindow() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let before = Conversation(posts: Conversation.posts(3, newest: 1_793_502_240, replies: 1), historyPage: 2)
        _ = try await BudgetedArchive().untilComplete(before.answer, into: output)
        var after = before
        after.posts = Conversation.posts(3, newest: 1_793_502_240, replies: 2)
        let current = after

        let failed = try await BudgetedArchive().call({ call in
            call.parameters["cursor"] == nil ? current.answer(call) : Ending.otherSlackError.answer
        }, into: output)

        expectError(failed.result, containing: ["(2 messages written) is kept, and calling the tool again continues "
                                                + "from there."])
        let next = try await BudgetedArchive().call(current.answer, into: output)
        #expect(next.complete && next.lookbackComplete && next.count("conversations.replies") == 1)
        #expect(try BudgetedArchive.archived(output).count == 9)
        let tool = try #require(SlackToolHandler.tools.first { $0.name == ArchiveToolTests.tool })
        #expect(tool.description?.contains("the message says how many messages were written and whether the next call "
                                           + "continues from there or reads the same range again") == true)
    }

    /// The manifest on disk while page 3 is asked for: what a killed
    /// process or a Mac that lost power leaves.
    // spectra-scenario: slack-chat-archive / The process ends during a run / the manifest while page 3 is read
    @Test("spec: while page 3 is read the manifest already says to continue below page 2")
    func savedBeforeTheNextPage() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: Conversation.posts(3, newest: 1_793_498_700), historyPage: 1)
        let seen = SeenManifests()

        _ = try await BudgetedArchive(arguments: Self.lookback0).call({ call in
            if call.method == "conversations.history" { seen.add(try? ArchiveRangeTests.state(output)) }
            return conversation.answer(call)
        }, into: output)

        #expect(try seen.all == [nil] + ["1793498700", "1793498640"].map {
            try ArchiveRangeTests.expected("""
                "newest_ts": null, "newest_reply_ts": {},
                "continuation": {"top_ts": "1793498700.000100", "below_ts": "\($0).000100"}
                """)
        })
        #expect(try ArchiveRangeTests.state(output)["continuation"] == nil)
    }

    final class SeenManifests: @unchecked Sendable {
        private let lock = NSLock()
        private var states: [NSDictionary?] = []
        func add(_ state: NSDictionary?) { lock.withLock { states.append(state) } }
        var all: [NSDictionary?] { lock.withLock { states } }
    }

    /// The messages listed before the failing thread are written, and the
    /// parent's replies wait for the next call. Names are looked up first,
    /// so when Slack refuses that, the thread is not asked for, the stop is
    /// a rate limit and nothing is written.
    @Test("an error on a thread's replies writes the messages before it when their names can be looked up",
          arguments: [true, false])
    func errorOnReplies(namesAnswer: Bool) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [
            .init(ts: "1793498700.000100"),
            .init(ts: "1793494800.000100", replies: [.init(ts: "1793494860.000100")]),
        ])

        let failed = try await BudgetedArchive(arguments: Self.lookback0).call({ call in
            switch call.method {
            case "conversations.replies": return Ending.network.answer
            case "users.info" where !namesAnswer: return ArchivePartialProgressTests.rateLimited
            default: return conversation.answer(call)
            }
        }, into: output)

        if namesAnswer {
            expectError(failed.result, containing: [Ending.network.phrase])
            #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
                "newest_ts": null, "newest_reply_ts": {},
                "continuation": {"top_ts": "1793498700.000100", "below_ts": "1793498700.000100"}
                """))
        } else {
            #expect(failed.stoppedReason == "rate_limited" && failed.count("conversations.replies") == 0)
            #expect(!FileManager.default.fileExists(atPath: output.path), "created: \(output.listing())")
        }
        let rest = try await BudgetedArchive(arguments: Self.lookback0).untilComplete(conversation.answer, into: output)
        #expect(rest.last?.complete == true)
        #expect(try Set(BudgetedArchive.archived(output)) == conversation.allTS)
    }

    /// A range with another bound is saved over the recorded one while its
    /// walk is unfinished; once the walk reaches its bound the recorded one
    /// is put back, also when the call then ends with an error. Here the
    /// lookback window is still being listed on page 3.
    @Test("an after_ts range that reached its bound before an error leaves the range recorded with another bound")
    func otherRangeKept() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveContinuationTests.preset(output, manifest: ArchiveManifestSafetyTests.manifest([
            "newest_ts": #""1793390000.000100""#, "range": ArchiveRangeTests.otherRange,
        ]))
        let conversation = Conversation(posts: [
            .init(ts: "1793498700.000100"), .init(ts: "1793494800.000100"), .init(ts: "1793390000.000100"),
            .init(ts: "1793380000.000100"),
        ], historyPage: 1)
        var archive = BudgetedArchive()
        archive.arguments["after_ts"] = .string("1793490000.000100")

        let failed = try await archive.call({ call in
            call.parameters["cursor"] == "3" ? Ending.network.answer : conversation.answer(call)
        }, into: output)

        expectError(failed.result, containing: [Ending.network.phrase])
        #expect(try Set(BudgetedArchive.archived(output)) == ["1793498700.000100", "1793494800.000100"])
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": "1793390000.000100", "newest_reply_ts": {}, "range": \(ArchiveRangeTests.otherRange)
            """))
    }

    /// The same when Slack simply has no more pages, so that the walk
    /// reached its bound only after its last page was saved, and what fails
    /// comes after the walk: the replies of a cut thread.
    @Test("a stop after an after_ts range was read to its end leaves the range recorded with another bound",
          arguments: [true, false])
    func otherRangeKeptAfterTheWalk(rateLimited: Bool) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let cut = #""newest_reply_ts": {"\#(ArchiveUnfinishedThreadTests.oldParent)": "\#(ArchiveUnfinishedThreadTests.thousandth)"}, "#
            + #""unfinished_threads": ["\#(ArchiveUnfinishedThreadTests.oldParent)"]"#
        try ArchiveContinuationTests.preset(output, manifest: ArchiveManifestSafetyTests.manifest([
            "newest_ts": #""1793390000.000100""#, "range": ArchiveRangeTests.otherRange,
            "newest_reply_ts": #"{"\#(ArchiveUnfinishedThreadTests.oldParent)": "\#(ArchiveUnfinishedThreadTests.thousandth)"}"#,
            "unfinished_threads": #"["\#(ArchiveUnfinishedThreadTests.oldParent)"]"#,
        ]))
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100")])
        var archive = BudgetedArchive(arguments: Self.lookback0)
        archive.arguments["after_ts"] = .string("1793490000.000100")

        let stopped = try await archive.call({ call in
            guard call.method == "conversations.replies" else { return conversation.answer(call) }
            return rateLimited ? ArchivePartialProgressTests.rateLimited : Ending.network.answer
        }, into: output)

        #expect(stopped.result.isError == !rateLimited, "\(text(stopped.result))")
        #expect(try BudgetedArchive.archived(output) == ["1793498700.000100"])
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": "1793390000.000100", \(cut), "range": \(ArchiveRangeTests.otherRange)
            """))
    }

    @Test("an error before anything was written leaves the manifest byte-identical and adds nothing to the message")
    func errorOnFirstPage() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveContinuationTests.preset(output, manifest: ArchiveContinuationTests.pending)

        let failed = try await BudgetedArchive(arguments: Self.lookback0).call({ _ in Ending.network.answer }, into: output)

        expectError(failed.result, containing: [Ending.network.phrase])
        #expect(!text(failed.result).contains("What this call archived"))
        #expect(try output.read(ArchiveManifestTests.manifestPath) == ArchiveContinuationTests.pending)
    }

    /// Nothing is skipped for good: 40 seeded conversations that grow
    /// between calls, archived with small random budgets and page limits
    /// while Slack fails at random (a rate limit, a network error, a
    /// cancellation, a dead session), hold every message once in the end.
    @Test("random budgets, page limits and failures never lose or repeat a message", arguments: 0..<40)
    func randomRuns(seed: Int) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        var random = SeededGenerator(seed: UInt64(seed))
        var conversation = Conversation(posts: [], historyPage: Int.random(in: 1...4, using: &random),
                                        repliesPage: Int.random(in: 1...3, using: &random))
        var time = 1_793_400_000
        func grow() {
            for _ in 0..<Int.random(in: 0...3, using: &random) {
                time += 10
                conversation.posts.insert(.init(ts: Conversation.ts(time), user: "U0\(Int.random(in: 2...6, using: &random))"),
                                          at: 0)
            }
            for _ in 0..<Int.random(in: 0...4, using: &random) where !conversation.posts.isEmpty {
                time += 1
                let index = Int.random(in: 0..<conversation.posts.count, using: &random)
                conversation.posts[index].replies.append(.init(ts: Conversation.ts(time), user: "U07"))
            }
        }
        for _ in 0..<8 { grow() }
        for step in 0..<25 {
            var archive = BudgetedArchive(budget: Int.random(in: 1...12, using: &random),
                                          maxPages: Int.random(in: 1...4, using: &random))
            // Now and then a range of its own, from a fixed set of bounds. Not
            // before a first archive recorded anything: a range would set
            // the bookmark then, and what is older is left out on purpose.
            let manifest = try? ArchiveManifestTests.manifest(output)
            let hasStarted = manifest?["newest_ts"] is String || manifest?["continuation"] != nil
            if hasStarted, Int.random(in: 0..<4, using: &random) == 0 {
                archive.arguments["after_ts"] = .string(Conversation.ts(1_793_400_000 + 80 * Int.random(in: 0...2, using: &random)))
            }
            let failAt = Int.random(in: 0...20, using: &random)
            let failure = [Ending.network.answer, Ending.cancelled.answer, Ending.sessionInvalid.answer,
                           ArchivePartialProgressTests.rateLimited].randomElement(using: &random)!
            let counter = CallCounter()
            let current = conversation
            let outcome = try await archive.call({ call in
                counter.next() == failAt ? failure : current.answer(call)
            }, into: output)
            #expect(outcome.stoppedReason != "no_progress", "seed \(seed), step \(step): \(outcome.fields)")
            if step < 12 { grow() }
        }

        let outcomes = try await BudgetedArchive(budget: 5).untilComplete(conversation.answer, into: output)

        #expect(outcomes.last?.complete == true && outcomes.last?.lookbackComplete == true, "seed \(seed)")
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == Set(archived).count, "seed \(seed): a message twice")
        #expect(Set(archived) == conversation.allTS,
                "seed \(seed): missing \(conversation.allTS.subtracting(archived).sorted())")
    }

    final class CallCounter: @unchecked Sendable {
        private let lock = NSLock()
        private var count = 0
        func next() -> Int { lock.withLock { defer { count += 1 }; return count } }
    }
}

/// SplitMix64, so a seed gives the same run on every machine.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
