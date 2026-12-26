import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// A conversation with threads, served the way Slack pages it, in pages as
/// small as a test wants. Every user has a name.
struct ThreadedConversation: Sendable {
    struct Post: Sendable {
        let ts: String
        var user = "U02"
        var text = "m"
        /// Oldest first.
        var replies: [Post] = []
    }

    /// Top-level messages, newest first.
    var posts: [Post]
    var historyPage = 200
    /// Replies per `conversations.replies` page, the parent Slack repeats
    /// on every page not counted.
    var repliesPage = 200

    /// `seconds` since 1970 as a ts.
    static func ts(_ seconds: Int) -> String { "\(seconds).000100" }

    /// `count` posts 60 s apart, the newest at `newest`, each with
    /// `replies` replies one second apart.
    static func posts(_ count: Int, newest: Int, replies: Int = 0) -> [Post] {
        (0..<count).map { index in
            let at = newest - 60 * index
            return Post(ts: ts(at), replies: (0..<replies).map { Post(ts: ts(at + 1 + $0), user: "U03", text: "r") })
        }
    }

    /// Every message, replies included.
    var allTS: Set<String> { Set(posts.flatMap { [$0.ts] + $0.replies.map(\.ts) }) }

    @Sendable func answer(_ call: SlackCall) -> ScriptedAnswer {
        switch call.method {
        case "conversations.history":
            let listed = posts.filter { Self.isListed($0.ts, call) }
            let (page, next) = Self.page(listed, size: historyPage, call)
            return .body(ArchiveFake.history(page.map(Self.json), cursor: next))
        case "conversations.replies":
            guard let parent = posts.first(where: { $0.ts == call.parameters["ts"] }) else {
                return .body(Fake.slackError("thread_not_found"))
            }
            let (page, next) = Self.page(parent.replies.filter { Self.isListed($0.ts, call) }, size: repliesPage, call)
            let messages = [Self.json(parent)] + page.map { Self.json($0, in: parent.ts) }
            let metadata = next.map { #","response_metadata":{"next_cursor":"\#($0)"}"# } ?? ""
            return .body(#"{"ok":true,"messages":[\#(messages.joined(separator: ","))],"has_more":\#(next != nil)\#(metadata)}"#)
        case "users.info":
            let user = call.parameters["user"] ?? ""
            return .body(ArchiveFake.user(user, display: "Name \(user)"))
        default:
            return .body(Fake.slackError("no_scripted_answer"))
        }
    }

    /// Slack's `oldest` and `latest`, both exclusive.
    private static func isListed(_ ts: String, _ call: SlackCall) -> Bool {
        (call.parameters["latest"].map { SlackDayFile.precedes(ts, $0) } ?? true)
            && (call.parameters["oldest"].map { SlackDayFile.precedes($0, ts) } ?? true)
    }

    private static func page(_ posts: [Post], size: Int, _ call: SlackCall) -> ([Post], String?) {
        let start = Int(call.parameters["cursor"] ?? "0") ?? 0
        return (Array(posts.dropFirst(start).prefix(size)), start + size < posts.count ? String(start + size) : nil)
    }

    private static func json(_ post: Post) -> String {
        guard let latest = post.replies.last?.ts else {
            return #"{"user":"\#(post.user)","text":"\#(post.text)","ts":"\#(post.ts)"}"#
        }
        return #"{"user":"\#(post.user)","text":"\#(post.text)","ts":"\#(post.ts)","thread_ts":"\#(post.ts)","#
            + #""reply_count":\#(post.replies.count),"latest_reply":"\#(latest)"}"#
    }

    private static func json(_ reply: Post, in parent: String) -> String {
        #"{"user":"\#(reply.user)","text":"\#(reply.text)","ts":"\#(reply.ts)","thread_ts":"\#(parent)"}"#
    }
}

/// One archive call: its result as JSON fields, and what it asked Slack.
struct ArchiveCallOutcome {
    let result: CallTool.Result
    let calls: [SlackCall]

    var fields: NSDictionary {
        ((try? JSONSerialization.jsonObject(with: Data(text(result).utf8))) as? NSDictionary) ?? [:]
    }
    var complete: Bool { fields["complete"] as? Bool ?? false }
    var lookbackComplete: Bool { fields["lookback_complete"] as? Bool ?? false }
    var stoppedReason: String? { fields["stopped_reason"] as? String }

    func count(_ method: String) -> Int { calls.filter { $0.method == method }.count }
}

/// Archives with a request budget, once or until a call is complete.
struct BudgetedArchive {
    var budget = SlackToolHandler.archiveRequestBudget
    var maxPages = SlackToolHandler.archiveHistoryMaxPages
    var now = ArchiveManifestTests.firstRun
    var arguments: [String: Value] = ArchiveManifestTests.lookback30

    func call(_ respond: @escaping MethodTransport.Responder,
              into output: TemporaryDirectory) async throws -> ArchiveCallOutcome {
        let slack = MethodTransport(respond)
        var handler = ArchiveManifestTests.at(now, try await readHandler(slack).0)
        handler.archiveRequestBudget = budget
        handler.archiveMaxPages = maxPages
        let result = await ArchiveToolTests.archive(handler, into: output, arguments)
        return ArchiveCallOutcome(result: result, calls: slack.calls)
    }

    /// Calls until one is complete and listed its whole window, at most
    /// `limit` times.
    func untilComplete(_ respond: @escaping MethodTransport.Responder, into output: TemporaryDirectory,
                       limit: Int = 400) async throws -> [ArchiveCallOutcome] {
        var outcomes: [ArchiveCallOutcome] = []
        while outcomes.count < limit {
            let outcome = try await call(respond, into: output)
            outcomes.append(outcome)
            if outcome.complete && outcome.lookbackComplete { break }
        }
        return outcomes
    }

    /// The ts of every block in the day files, one entry per block.
    static func archived(_ output: TemporaryDirectory) throws -> [String] {
        try ArchiveContinuationTests.anchors(output).map {
            String($0.dropFirst("<!-- msg:".count).dropLast(" -->".count))
        }
    }
}
