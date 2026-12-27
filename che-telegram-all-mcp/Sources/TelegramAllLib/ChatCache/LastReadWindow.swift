/// Which of the fetched messages `get_chat_history` with `since_last_read` returns, and whether the chat's
/// last-read mark may move to the newest of them (capability telegram-chat-cache; PsychQuant/che-msg#100).
///
/// The mark says that every message up to it has been returned by the server, except before the first mark
/// and where a caller accepted a gap. So it moves only when nothing between the old mark and the new one can
/// have been left out, by the rule of the archive's `bookmark_safe`.
public struct LastReadWindow: Sendable {
    /// Who answered the read.
    public enum Source: Equatable, Sendable {
        /// `synced`: whether TDLib was synced with Telegram while the messages were fetched.
        case tdlib(synced: Bool)
        case localCache
    }

    /// Why the mark stays where it is, although there are new messages or some can be missing. The words are those of
    /// `archive_chat_to_markdown`'s `bookmark_unsafe_reason`.
    public enum Held: String, Sendable {
        case incomplete
        case localCache = "local-cache"
        case notSynced = "not-synced"
    }

    /// The most messages one read of the history returns.
    public static let largestRead = 10_000

    /// The ids to return, newest first.
    public let returned: [Int64]
    private let mark: Int64?
    /// Every message newer than this id is among the returned ones.
    public let coveredAfter: Int64

    /// How many messages to ask for so that `cap` new ones can be told from more than that.
    public static func fetchLimit(cap: Int) -> Int { min(cap + 1, largestRead) }

    /// `fetched` are the chat's newest messages, newest first, as read with `fetchLimit(cap:)`.
    public init(fetched: [Int64], mark: Int64?, cap: Int) {
        self.mark = mark
        returned = Array(fetched.filter { $0 > mark ?? .min }.prefix(cap))
        let readTheWholeChat = fetched.count < Self.fetchLimit(cap: cap)
        let oldest = returned.min() ?? .min
        coveredAfter = fetched.filter { $0 < oldest }.max() ?? (readTheWholeChat ? .min : max(oldest, .min + 1) - 1)
    }

    /// The chat's mark after the call, provided it can be stored, and why it stays when there are new
    /// messages it does not cover, or when some can be missing from the answer. With `allowGap` it may leave out messages that were not returned.
    public func outcome(answeredBy source: Source, allowGap: Bool = false) -> (mark: Int64?, held: Held?) {
        guard returned.isEmpty || allowGap || mark ?? .max >= coveredAfter else { return (mark, .incomplete) }
        switch source {
        case .localCache: return (mark, .localCache)
        case .tdlib(synced: false): return (mark, .notSynced)
        case .tdlib(synced: true): return (returned.max() ?? mark, nil)
        }
    }
}
