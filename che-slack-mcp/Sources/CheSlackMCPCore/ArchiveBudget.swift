import Foundation
import SlackWebLib

extension SlackToolHandler {
    /// Slack requests one archive call makes at most: about 6 minutes at
    /// the default 350 ms pacing, waits for a rate limit not counted. Our own
    /// choice, without a measurement behind it. `ArchiveRequestBudget` says
    /// what counts, and when a call may go past it.
    static let archiveRequestBudget = 1000
}

/// The Slack requests one archive call has made, against its limit (spec:
/// slack-chat-archive, "Archive request budget"). A history page, a page of
/// a thread's replies and a name lookup count one each; the client's
/// retries after a rate limit do not.
///
/// The archiver asks `isUsedUp` before each history page, each thread it
/// would read and each message that needs a name not looked up yet, never
/// inside one, and then stops the call; a message that costs no request is
/// still written. Two things may take a call past the limit:
/// - the names of a message or thread already read, which are looked up all
///   the same: a message is written only with its sender's name, so stopping
///   before the lookup would discard what was read, and the next call would
///   spend its budget on it again. Only the last message or thread read goes
///   over: by the senders of at most one thread read, and by mentioned users
///   only up to `namesPastLimit`, because one message can mention thousands;
/// - whatever comes before the call has moved the archive forward, one cut
///   thread included when the walk wrote no new message. Calling again with
///   the same arguments thus ends.
struct ArchiveRequestBudget {
    /// How far past the limit mentioned users are still looked up: enough
    /// for one thread read (1000 replies). Our own choice; a block is never
    /// written again, so a smaller number would leave ids in it for good.
    static let namesPastLimit = 1000

    let limit: Int
    private(set) var used = 0
    /// The senders of the thread just read who are not looked up yet: kept
    /// free of the requests mentions may use, so that a mention in an early
    /// reply does not add to how far past the limit the call goes.
    private var awaitingSenders: Set<String> = []
    /// Whether the call has read a message to write, or moved a thread's
    /// record in the manifest, so that the next call starts further on.
    private(set) var hasMovedForward = false

    init(limit: Int) { self.limit = limit }

    private var left: Int { limit - used }

    /// Whether the call stops before what it would do next.
    var isUsedUp: Bool { hasMovedForward && left <= 0 }

    /// Whether another mentioned user may be looked up; if not, the mention
    /// is written as the id, as for a user Slack does not know.
    var takesMentions: Bool { used + awaitingSenders.count < limit + Self.namesPastLimit }

    /// How many pages of a thread may be read: what is left, at least one.
    var replyPages: Int { min(SlackWebClient.repliesMaxPages, max(1, left)) }

    mutating func spend(_ requests: Int) { used += requests }
    mutating func movedForward() { hasMovedForward = true }
    /// Takes `movedForward` back: what was read had all been archived.
    mutating func movedNothing() { hasMovedForward = false }

    mutating func awaitSenders(_ users: some Sequence<String>) { awaitingSenders = Set(users) }
    func awaits(_ user: String) -> Bool { awaitingSenders.contains(user) }

    /// Counts the lookup of `user`'s name.
    mutating func spendName(of user: String) {
        awaitingSenders.remove(user)
        spend(1)
    }
}

extension ConversationArchiver.Summary {
    /// The budget stopped the call, or cut a thread short. `complete` is
    /// left as it is: false unless every new message was written and only
    /// the rest of the lookback window was not looked at.
    mutating func stopRequestBudget(limit: Int) {
        stopped_reason = .request_budget
        guard !complete else {
            note = "All new messages were written, but this call used its budget of \(limit) Slack requests before it "
                + "had checked the whole lookback window, so the thread parents in the rest of the window were not "
                + "checked for new replies. The next call without after_ts and since_date goes on with them."
            return
        }
        note = "This call used its budget of \(limit) Slack requests, so it stopped early with "
            + "\(Self.messages(new_messages)) written. Calling the tool again continues from there."
    }

    /// The call is not complete, wrote nothing and moved nothing the next
    /// call would continue from (spec: "Archive call that cannot move
    /// forward").
    mutating func stopNoProgress() {
        stopped_reason = .no_progress
        note = "This call found nothing new to write and nowhere to go on from, although Slack says there is more. "
            + "Calling the tool again the same way will not help while Slack keeps answering like this."
    }

    static func messages(_ count: Int) -> String { count == 1 ? "1 message" : "\(count) messages" }
}

/// An error that ended a run after it had archived something: `cause`, and
/// a sentence saying what is kept.
struct ArchiveInterrupted: Error {
    let cause: any Error
    let kept: String

    /// Nil when the run had written nothing and recorded nothing, so there
    /// is nothing to add to `cause`. `recorded`: whether the manifest now
    /// says where the next call continues.
    init?(cause: any Error, written: Int, recorded: Bool) {
        guard written > 0 || recorded else { return nil }
        self.cause = cause
        kept = "What this call archived before that (\(ConversationArchiver.Summary.messages(written)) written) is kept, "
            + (recorded ? "and calling the tool again continues from there."
                : "and calling the tool again reads the same range again and leaves it as it is.")
    }
}
