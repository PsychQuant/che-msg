import Foundation
import Synchronization

/// What stopped archive calls leave for the next calls of this server
/// process (spec: slack-chat-archive, "Work remembered between calls"), so
/// that calls always stopped at the same request still get further. It is
/// used only to skip requests such a call already made. It holds names, so
/// it stays in memory: never in the manifest, on disk or in a result.
///
/// Per archive (`Key`):
/// - the names found for a message a call was stopped at, until that
///   message is written;
/// - the threads of the lookback window whose replies came back empty.
///
/// Both are dropped by the first call that ends without an error or a rate
/// limit, and the names also once their message is written. The conversation's
/// `ArchiveLock` keeps two calls from using one archive's memory at once;
/// the mutex is for calls on different archives.
final class ArchiveMemory: Sendable {
    /// One archive: the account the names were read with, and the directory,
    /// since each `output_dir` has its own manifest and day files.
    struct Key: Hashable, Sendable {
        let teamID: String
        let userID: String
        let conversationID: String
        let outputDir: String
    }

    /// The question a thread answered with no reply: Slack's `latest_reply`
    /// and the reply bookmark it was asked with. Forgotten once either is
    /// seen to differ.
    struct EmptyThread: Equatable, Sendable {
        let latestReply: String?
        let after: String?
    }

    struct Entry: Equatable, Sendable {
        /// By message ts, then by user id.
        var names: [String: [String: DirectMessageNames.Name]] = [:]
        /// By parent ts.
        var emptyThreads: [String: EmptyThread] = [:]

        var isEmpty: Bool { names.isEmpty && emptyThreads.isEmpty }
    }

    /// How much is kept. Our own choices: the names are more than one Slack
    /// message (40000 characters) can mention, and the threads as many as
    /// one call lists.
    struct Limits: Sendable {
        var archives = 20
        var names = 5000
        var threads = SlackToolHandler.archiveHistoryMaxPages * SlackToolHandler.archivePageSize
    }

    private struct State {
        var entries: [Key: Entry] = [:]
        /// The keys of `entries`, the one stored longest ago first.
        var order: [Key] = []
        /// The workspaces of the last index read.
        var imported: Set<String> = []
        /// How often an index lacked a workspace the one before had, and
        /// per workspace the last time.
        var removals = 0
        var lastRemoval: [String: Int] = [:]

        mutating func remove(_ key: Key) {
            entries[key] = nil
            order.removeAll { $0 == key }
        }
    }

    private let limits: Limits
    private let state = Mutex(State())

    init(limits: Limits = Limits()) { self.limits = limits }

    /// How often a workspace was found removed. A call reads it before it
    /// reads the index, for `store`.
    var removals: Int { state.withLock { $0.removals } }

    func recall(_ key: Key) -> Entry { state.withLock { $0.entries[key] ?? Entry() } }

    /// Replaces what is kept for `key`; an empty entry removes it. Does
    /// nothing when the workspace was found removed after `started`, the
    /// `removals` the call began with: what it found is from before that.
    /// Past `limits`, the archive stored longest ago goes, the oldest
    /// parents (the first to leave the lookback window), and the names of
    /// the oldest messages.
    func store(_ entry: Entry, for key: Key, since started: Int) {
        let kept = bounded(entry)
        state.withLock { state in
            guard state.lastRemoval[key.teamID] ?? 0 <= started else { return }
            state.remove(key)
            guard !kept.isEmpty else { return }
            state.entries[key] = kept
            state.order.append(key)
            while state.order.count > limits.archives { state.remove(state.order[0]) }
        }
    }

    /// Drops everything about workspaces not in `teamIDs`: `slack-all auth
    /// remove` runs in another process, so a removal is seen when a tool
    /// call reads the list of workspaces.
    func keepOnly(teamIDs: some Sequence<String>) {
        let teamIDs = Set(teamIDs)
        state.withLock { state in
            let removed = state.imported.subtracting(teamIDs)
            state.imported = teamIDs
            if !removed.isEmpty { state.removals += 1 }
            for team in removed { state.lastRemoval[team] = state.removals }
            for key in state.order where !teamIDs.contains(key.teamID) { state.remove(key) }
        }
    }

    private func bounded(_ entry: Entry) -> Entry {
        var kept = entry
        var left = limits.names
        for (message, names) in entry.names.sorted(by: { SlackDayFile.precedes($1.key, $0.key) }) {
            kept.names[message] = left == 0 ? nil
                : Dictionary(uniqueKeysWithValues: names.prefix(left).map { ($0.key, $0.value) })
            left -= min(left, names.count)
        }
        if entry.emptyThreads.count > limits.threads {
            let newest = entry.emptyThreads.sorted { SlackDayFile.precedes($1.key, $0.key) }.prefix(limits.threads)
            kept.emptyThreads = Dictionary(uniqueKeysWithValues: newest.map { ($0.key, $0.value) })
        }
        return kept
    }
}
