import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "Archive request budget" and "Archive call that
/// cannot move forward": one call makes at most 1000 Slack requests, and a
/// call the budget stops always left the archive further than it found it,
/// so calling again the same way ends. Runs are at 2026-11-01 11:05 (`1793502300`).
@Suite("archive_conversation_to_markdown request budget")
struct ArchiveBudgetTests {
    typealias Conversation = ThreadedConversation

    /// The spec's arithmetic. Every reply page holds one reply. Call 1:
    /// 1 history page, 5 reply pages for each of the newest 199 parents
    /// (996 so far) and 2 names waiting (Alex, Kim) leave 2 pages for the
    /// 200th: 1000. Call 2: 1 history page, 5 pages for each of the other 50
    /// parents, the 3 replies left of the cut thread and 2 names: 256.
    // spectra-scenario: slack-chat-archive / A first archive larger than one call's budget / 250 threads of 5 reply pages each
    @Test("spec: 250 threads of 5 reply pages stop at 1000 requests, then take 256 and 1, every message written once")
    func largeFirstArchive() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: Conversation.posts(250, newest: 1_793_502_240, replies: 5), repliesPage: 1)
        let archive = BudgetedArchive(arguments: ArchivePartialProgressTests.lookback0)

        let first = try await archive.call(conversation.answer, into: output)

        #expect(first.calls.count == 1000)
        #expect(first.count("conversations.history") == 1 && first.count("conversations.replies") == 997
                    && first.count("users.info") == 2)
        expectJSON(first.result, #"{"complete":false,"conversation_id":"C01","files":["T01/C01/2026-11-01.md"],"#
                   + #""lookback_complete":false,"new_messages":1197,"note":"This call used its budget of 1000 Slack "#
                   + #"requests, so it stopped early with 1197 messages written. Calling the tool again continues from "#
                   + #"there.","skipped_messages":0,"stopped_reason":"request_budget","team_id":"T01","#
                   + #""thread_replies":997,"top_level_messages":200,"utc_offset":"+08:00"}"#)
        // The 200th parent is 199 minutes below the newest; 2 of its 5
        // replies were read.
        let cut = 1_793_502_240 - 60 * 199
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": null, "newest_reply_ts": {"\(cut).000100": "\(cut + 2).000100"},
            "unfinished_threads": ["\(cut).000100"],
            "continuation": {"top_ts": "1793502240.000100", "below_ts": "\(cut).000100"}
            """))

        let second = try await archive.call(conversation.answer, into: output)
        let third = try await archive.call(conversation.answer, into: output)

        #expect(second.calls.count == 256 && !second.complete && second.stoppedReason == nil, "\(second.fields)")
        #expect(third.calls.count == 1 && third.complete, "\(third.fields)")
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == 1500 && Set(archived) == conversation.allTS)
    }

    /// The budget cuts the last thread, but the page was listed to its end
    /// and Slack has no other: the walk is done, only the thread is not.
    @Test("a thread the budget cuts on the last page leaves only the thread to continue")
    func budgetCutsOnlyTheThread() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: Conversation.posts(2, newest: 1_793_502_240, replies: 3), repliesPage: 2)

        let first = try await BudgetedArchive(budget: 6).call(conversation.answer, into: output)

        #expect(first.stoppedReason == "request_budget" && !first.complete && first.lookbackComplete, "\(first.fields)")
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": "1793502240.000100", "unfinished_threads": ["1793502180.000100"],
            "newest_reply_ts": {"1793502240.000100": "1793502243.000100", "1793502180.000100": "1793502182.000100"}
            """))
        let second = try await BudgetedArchive(budget: 6).call(conversation.answer, into: output)
        #expect(second.complete && second.fields["new_messages"] as? Int == 1, "\(second.fields)")
    }

    enum Shape: String, CaseIterable, CustomTestStringConvertible {
        case firstArchive, lookbackReplies, unfinishedThreads, explicitRange
        var testDescription: String { rawValue }
    }

    /// Whatever the budget, calling until `complete` ends, with every
    /// message written once. `lookbackReplies` is the case where stopping as
    /// a rate limit does would never end: every new message is written, and
    /// only parents already archived have new replies. In
    /// `unfinishedThreads` the parents are 60 days old, so only the manifest
    /// names them. Pages hold 3 messages and 2 replies.
    // spectra-scenario: slack-chat-archive / A budget smaller than one page of work / budgets of 1, 2, 3 and 7
    @Test("spec: whatever the budget, calling again ends with every message written once",
          arguments: Shape.allCases, [1, 2, 3, 7])
    func everyBudgetEnds(shape: Shape, budget: Int) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        var archive = BudgetedArchive(budget: budget)
        var newest = 1_793_502_240
        if shape == .unfinishedThreads { newest -= 60 * ArchiveManifestTests.day }
        var before = Conversation(posts: Conversation.posts(8, newest: newest, replies: 1), historyPage: 3, repliesPage: 2)
        var after = before
        after.posts = zip(before.posts, Conversation.posts(8, newest: newest, replies: 7)).map { old, new in
            Conversation.Post(ts: old.ts, replies: old.replies + new.replies.dropFirst())
        }
        switch shape {
        case .firstArchive: before.posts = []
        case .explicitRange:
            before.posts = []
            archive.arguments["after_ts"] = .string("1793400000.000100")
        case .lookbackReplies:
            _ = try await BudgetedArchive().untilComplete(before.answer, into: output)
        case .unfinishedThreads:
            _ = try await BudgetedArchive().untilComplete(before.answer, into: output)
            let parents = before.posts.map(\.ts).reversed()
            let bookmarks = before.posts.map { #""\#($0.ts)": "\#($0.replies[0].ts)""# }.joined(separator: ", ")
            try ArchiveContinuationTests.preset(output, manifest: ArchiveManifestSafetyTests.manifest([
                "newest_ts": #""\#(newest).000100""#, "newest_reply_ts": "{\(bookmarks)}",
                "unfinished_threads": "[" + parents.map { #""\#($0)""# }.joined(separator: ", ") + "]",
            ]))
        }

        let outcomes = try await archive.untilComplete(after.answer, into: output)

        #expect(outcomes.last?.complete == true, "\(outcomes.count) calls, the last \(String(describing: outcomes.last?.fields))")
        #expect(outcomes.allSatisfy { $0.result.isError == false && $0.stoppedReason != "no_progress" })
        #expect(outcomes.contains { $0.stoppedReason == "request_budget" })
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == Set(archived).count && Set(archived) == after.allTS)
    }

    /// Every new message is written and only the lookback window is left:
    /// `complete` stays true, as for the page limit there, and the threads
    /// read are recorded, so the next call goes on with the others.
    // spectra-scenario: slack-chat-archive / Budget used up inside the lookback window / three archived threads with new replies and a budget of 3
    @Test("spec: a budget used up inside the lookback window keeps complete true and records the threads read")
    func budgetInsideWindow() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let before = Conversation(posts: Conversation.posts(3, newest: 1_793_502_240, replies: 1))
        _ = try await BudgetedArchive().call(before.answer, into: output)
        let after = Conversation(posts: Conversation.posts(3, newest: 1_793_502_240, replies: 2))

        let first = try await BudgetedArchive(budget: 3).call(after.answer, into: output)

        #expect(first.complete && !first.lookbackComplete && first.stoppedReason == "request_budget", "\(first.fields)")
        #expect(first.fields["note"] as? String == "All new messages were written, but this call used its budget of 3 "
                    + "Slack requests before it had checked the whole lookback window, so the thread parents in the "
                    + "rest of the window were not checked for new replies. The next call without after_ts and "
                    + "since_date goes on with them.")
        #expect(first.count("conversations.replies") == 1)
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": "1793502240.000100",
            "newest_reply_ts": {"1793502240.000100": "1793502242.000100", "1793502180.000100": "1793502181.000100",
                                "1793502120.000100": "1793502121.000100"}
            """))

        let rest = try await BudgetedArchive(budget: 3).untilComplete(after.answer, into: output)

        #expect(rest.count == 2 && rest.allSatisfy { $0.count("conversations.replies") == 1 })
        #expect(try Set(BudgetedArchive.archived(output)) == after.allTS)
    }

    /// The range was archived already, so the first call reads it whole to
    /// its bound and uses up the budget there without a new message, and
    /// still continues the cut thread (200 replies). The range is recorded,
    /// so the second call lists one page of it and reads the other 100.
    @Test("a range read again whole does not keep the cut threads from being continued")
    func rangeDoesNotStarveThreads() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let old = Conversation.Post(ts: ArchiveUnfinishedThreadTests.oldParent,
                                    replies: ArchiveUnfinishedThreadTests.oldReplies.map { .init(ts: $0, user: "U02") })
        let conversation = Conversation(posts: Conversation.posts(2, newest: 1_793_498_700) + [old])
        var archive = BudgetedArchive()
        archive.arguments["after_ts"] = .string("1793490000.000100")
        _ = try await archive.call(conversation.answer, into: output)
        try ArchiveContinuationTests.preset(output, manifest: ArchiveUnfinishedThreadTests.cutOldThread)
        archive.budget = 2

        let outcomes = try await archive.untilComplete(conversation.answer, into: output)

        #expect(outcomes.count == 2 && outcomes.last?.complete == true, "\(outcomes.map(\.fields))")
        #expect(outcomes.first?.stoppedReason == "request_budget")
        #expect(outcomes.map { $0.count("conversations.replies") } == [1, 1])
        #expect(try BudgetedArchive.archived(output).count == 302)
    }

    /// Threads of unequal length, one reply per page, their parents 60 s
    /// apart and 60 days old: outside the window, so the manifest keeps no
    /// bookmark of a thread once it is finished.
    static func unequal(_ replies: [Int], newest: Int = 1_793_502_240 - 60 * ArchiveManifestTests.day) -> Conversation {
        Conversation(posts: replies.enumerated().map { index, count in
            let at = newest - 60 * index
            return Conversation.Post(ts: Conversation.ts(at),
                                     replies: (0..<count).map { .init(ts: Conversation.ts(at + 1 + $0), user: "U03") })
        }, repliesPage: 1)
    }

    /// An `after_ts` below them.
    static let belowUnequal = "1788000000.000100"

    // spectra-scenario: slack-chat-archive / A range whose threads are cut in different calls / threads of 1, 1, 2, 12 and 6 replies
    @Test("spec: an after_ts range older than the window ends although its threads are cut in different calls",
          arguments: [10, 1000])
    func rangeWithCutThreadsEnds(budget: Int) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Self.unequal([1, 1, 2, 12, 6])
        var archive = BudgetedArchive(budget: budget)
        archive.arguments["after_ts"] = .string(Self.belowUnequal)

        let outcomes = try await archive.untilComplete(conversation.answer, into: output, limit: 40)

        #expect(outcomes.last?.complete == true, "\(outcomes.count) calls, the last \(String(describing: outcomes.last?.fields))")
        #expect(outcomes.count == (budget == 10 ? 4 : 3))
        #expect(outcomes.allSatisfy { $0.stoppedReason != "no_progress" })
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == Set(archived).count && Set(archived) == conversation.allTS)
        #expect(try ArchiveRangeTests.state(output)["range"] == nil)
        // 1 + 1 + 2 + 5 + 5 pages, then 5 + 1, then 2: a thread read to its
        // end is not read again.
        if budget == 1000 {
            #expect(outcomes.map { $0.count("conversations.replies") } == [14, 6, 2], "\(outcomes.map(\.fields))")
        }
    }

    /// The calls end for any lengths and budget, and no two leave the same
    /// manifest behind.
    @Test("random ranges of unequal threads end, and no call leaves the manifest as an earlier one did", arguments: 0..<30)
    func randomRangesEnd(seed: Int) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        var random = SeededGenerator(seed: UInt64(seed))
        var conversation = Self.unequal((0..<Int.random(in: 1...12, using: &random)).map { _ in
            Int.random(in: 0...13, using: &random)
        })
        conversation.historyPage = Int.random(in: 1...12, using: &random)
        var archive = BudgetedArchive(budget: Int.random(in: 1...30, using: &random),
                                      maxPages: Int.random(in: 1...4, using: &random))
        archive.arguments["after_ts"] = .string(Self.belowUnequal)
        var states: Set<NSDictionary> = []
        var complete = false
        for _ in 0..<300 where !complete {
            let outcome = try await archive.call(conversation.answer, into: output)
            complete = outcome.complete
            #expect(try states.insert(ArchiveRangeTests.state(output)).inserted || complete,
                    "seed \(seed), call \(states.count + 1): \(outcome.fields)")
        }
        #expect(complete, "seed \(seed)")
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == Set(archived).count && Set(archived) == conversation.allTS, "seed \(seed)")
    }

    /// The price of ending: while a thread is cut, whichever range it is
    /// in, a call with another bound records its own range over the recorded
    /// one, whose next call then starts from its top again.
    @Test("a range that reaches its bound while a thread is cut replaces the range recorded with another bound")
    func cutThreadReplacesOtherRange() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let parent = ArchiveUnfinishedThreadTests.oldParent
        let bookmark = #"{"\#(parent)": "\#(ArchiveUnfinishedThreadTests.thousandth)"}"#
        try ArchiveContinuationTests.preset(output, manifest: ArchiveManifestSafetyTests.manifest([
            "newest_ts": #""1793390000.000100""#, "range": ArchiveRangeTests.otherRange,
            "newest_reply_ts": bookmark, "unfinished_threads": #"["\#(parent)"]"#,
        ]))
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100")])
        var archive = BudgetedArchive(budget: 2, arguments: ArchivePartialProgressTests.lookback0)
        archive.arguments["after_ts"] = .string("1793490000.000100")

        let outcome = try await archive.call(conversation.answer, into: output)

        #expect(!outcome.complete && outcome.stoppedReason == "request_budget", "\(outcome.fields)")
        #expect(try ArchiveRangeTests.state(output) == ArchiveRangeTests.expected("""
            "newest_ts": "1793390000.000100", "newest_reply_ts": \(bookmark), "unfinished_threads": ["\(parent)"],
            "range": {"oldest_ts": "1793490000.000100", "newest_ts": "1793498700.000100"}
            """))
    }

    /// Two bounds in turn: each call reads its range from the top again and
    /// records it over the other one, which uses up the budget without a new
    /// message. With a budget of 13 the range (12 history pages of one
    /// message, 1 name) just reaches its bound; with 8 it stops above it.
    /// The cut thread, older than both bounds, gets one reply per call.
    // spectra-scenario: slack-chat-archive / Cut threads under ranges read again / two bounds in turn over 12 archived messages
    @Test("spec: calls that alternate between two bounds still continue a cut thread", arguments: [13, 8])
    func alternatingBoundsContinueThreads(budget: Int) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let newest = 1_793_502_240 - 60 * ArchiveManifestTests.day
        let thread = Conversation.posts(1, newest: newest - ArchiveManifestTests.day, replies: 40)
        let conversation = Conversation(posts: Conversation.posts(12, newest: newest) + thread, historyPage: 1, repliesPage: 1)
        var before = conversation
        before.posts[12].replies = Array(thread[0].replies.prefix(15))
        _ = try await BudgetedArchive().untilComplete(before.answer, into: output)
        try ArchiveContinuationTests.preset(output, manifest: ArchiveManifestSafetyTests.manifest([
            "newest_ts": #""\#(newest).000100""#, "unfinished_threads": #"["\#(thread[0].ts)"]"#,
            "newest_reply_ts": #"{"\#(thread[0].ts)": "\#(thread[0].replies[14].ts)"}"#,
        ]))
        var archive = BudgetedArchive(budget: budget)

        for call in 1...25 {
            archive.arguments["after_ts"] = .string(Conversation.ts(newest - 3600 - call % 2))
            let outcome = try await archive.call(conversation.answer, into: output)
            #expect(outcome.fields["new_messages"] as? Int == 1, "call \(call): \(outcome.fields)")
            #expect(outcome.complete == (budget == 13 && call == 25), "call \(call): \(outcome.fields)")
        }

        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == 53 && Set(archived) == conversation.allTS)
        #expect(try ArchiveRangeTests.state(output)["unfinished_threads"] == nil)
    }

    /// Names are looked up over the budget rather than reading the message
    /// again in every call; the ones already needed count as used, so the
    /// next message waits.
    // spectra-scenario: slack-chat-archive / Names past the budget / a message that mentions five users with a budget of 2
    @Test("spec: the names of a message already read are looked up past the budget; the next message waits")
    func namesPastTheBudget() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let mentions = (10...14).map { "<@U\($0)>" }.joined(separator: " ")
        let conversation = Conversation(posts: [
            .init(ts: "1793498820.000100", text: mentions), .init(ts: "1793498700.000100", user: "U03"),
        ])

        let first = try await BudgetedArchive(budget: 2).call(conversation.answer, into: output)

        #expect(first.stoppedReason == "request_budget" && first.count("users.info") == 6, "\(first.calls)")
        #expect(try BudgetedArchive.archived(output) == ["1793498820.000100"])
        #expect(try output.read("T01/C01/2026-11-01.md").contains("@Name U14"))
        let second = try await BudgetedArchive(budget: 2).call(conversation.answer, into: output)
        #expect(second.stoppedReason == nil, "\(second.fields)")
        #expect(try BudgetedArchive.archived(output) == ["1793498700.000100", "1793498820.000100"])
    }

    /// One message can mention thousands of ids, each a request. The sender
    /// comes first, whatever the mentions cost.
    // spectra-scenario: slack-chat-archive / More mentions than a call looks up / a message with 3500 mentions
    @Test("spec: mentions are not looked up once a call has made its budget and 1000 more; the next call goes on")
    func mentionsAreBounded() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let mentions = (10_000..<13_500).map { "<@U\($0)>" }.joined(separator: " ")
        let conversation = Conversation(posts: [
            .init(ts: "1793498820.000100", user: "U03", text: mentions), .init(ts: "1793498700.000100", user: "U04"),
        ])

        let first = try await BudgetedArchive().call(conversation.answer, into: output)

        #expect(first.calls.count == 2000 && first.stoppedReason == "request_budget", "\(first.calls.count)")
        let day = try output.read("T01/C01/2026-11-01.md")
        #expect(day.contains(" Name U03**：") && day.contains("@Name U10000 "))
        #expect(day.contains("@Name U11997 @U11998 ") && day.contains(" @U13499"))
        let second = try await BudgetedArchive().call(conversation.answer, into: output)
        #expect(second.stoppedReason == nil && second.calls.count == 2, "\(second.fields)")
        #expect(try BudgetedArchive.archived(output) == ["1793498700.000100", "1793498820.000100"])
    }

    /// A block is never written again, so a reply that spends the lookups on
    /// mentions must not leave the senders after it without their names.
    @Test("senders keep their names when a reply before them mentions more people than a call looks up")
    func sendersBeforeMentions() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let mentions = (10_000..<11_200).map { "<@U\($0)>" }.joined(separator: " ")
        let replies = [Conversation.Post(ts: "1793498701.000100", text: mentions)]
            + (0..<20).map { .init(ts: Conversation.ts(1_793_498_702 + $0), user: "U5\($0)") }
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100", replies: replies)])

        let outcome = try await BudgetedArchive(budget: 10).call(conversation.answer, into: output)

        #expect(outcome.calls.count == 1010, "\(outcome.calls.count)")
        let day = try output.read("T01/C01/2026-11-01.md")
        #expect((0..<20).allSatisfy { day.contains(" Name U5\($0)** ") } && day.contains(" @U11199"))
    }

    /// 1 history page and 1 name use up a budget of 2 exactly; the other 4
    /// messages are from the same sender and cost no request.
    @Test("a call that reads everything with its last request is complete, not stopped")
    func budgetExactlyEnough() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: Conversation.posts(5, newest: 1_793_502_240))

        let outcome = try await BudgetedArchive(budget: 2).call(conversation.answer, into: output)

        #expect(outcome.calls.count == 2 && outcome.complete && outcome.stoppedReason == nil, "\(outcome.fields)")
    }

    /// The issue's stuck run: Slack says there is more, gives no cursor and
    /// no messages.
    // spectra-scenario: slack-chat-archive / Slack says there is more but gives nothing / has_more without messages or a cursor
    @Test("spec: has_more with no message and no cursor returns no_progress, also after a call that wrote something")
    func noProgress() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let stuck = #"{"ok":true,"messages":[],"has_more":true}"#
        let page = #"{"ok":true,"messages":[\#(ArchiveToolTests.alexPlain)],"has_more":true}"#
        let respond: MethodTransport.Responder = { call in
            switch call.method {
            case "conversations.history": return .body(call.parameters["latest"] == nil ? page : stuck)
            default: return ArchiveFake.users(["U02": "Alex"], call)
            }
        }

        let first = try await BudgetedArchive().call(respond, into: output)
        let state = try ArchiveRangeTests.state(output)
        let second = try await BudgetedArchive().call(respond, into: output)
        let third = try await BudgetedArchive().call(respond, into: output)

        #expect(!first.complete && first.stoppedReason == nil, "\(first.fields)")
        for outcome in [second, third] {
            expectJSON(outcome.result, #"{"complete":false,"conversation_id":"C01","files":[],"lookback_complete":false,"#
                       + #""new_messages":0,"note":"This call found nothing new to write and nowhere to go on from, "#
                       + #"although Slack says there is more. Calling the tool again the same way will not help while "#
                       + #"Slack keeps answering like this.","skipped_messages":0,"stopped_reason":"no_progress","#
                       + #""team_id":"T01","thread_replies":0,"top_level_messages":0,"utc_offset":"+08:00"}"#)
        }
        #expect(try ArchiveRangeTests.state(output) == state)
    }

    /// The same for a cut thread, on a conversation with nothing else to do;
    /// a new message makes the call one that moved.
    @Test("a cut thread Slack gives no more replies of returns no_progress, but not while messages arrive")
    func noProgressOnThread() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        try ArchiveContinuationTests.preset(output, manifest: ArchiveUnfinishedThreadTests.cutOldThread)
        let parent = ArchiveUnfinishedThreadTests.parentJSON(ArchiveUnfinishedThreadTests.oldParent, replies: 1300,
                                                             latest: "1788319300.000200")
        let replies = #"{"ok":true,"messages":[\#(parent)],"has_more":true}"#

        let stuck = try await BudgetedArchive().call(
            ArchiveToolTests.responder(history: ArchiveFake.history([]), replies: replies), into: output)
        let arriving = try await BudgetedArchive().call(
            ArchiveToolTests.responder(history: ArchiveFake.history([ArchiveToolTests.alexPlain]), replies: replies),
            into: output)

        #expect(stuck.stoppedReason == "no_progress" && !stuck.complete, "\(stuck.fields)")
        #expect(arriving.stoppedReason == nil && !arriving.complete, "\(arriving.fields)")
    }
}
