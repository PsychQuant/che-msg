import Foundation
import CheMCPKit
import SlackWebLib

/// `archive_conversation_to_markdown` (spec: slack-chat-archive; design:
/// 歸檔格式對齊 telegram-chat-archive, 第一版不下載檔案). Arguments are
/// checked first, so a refused argument reads no Keychain item, calls no
/// Slack method and writes no file.
extension SlackToolHandler {
    /// Top-level messages requested per `conversations.history` page: the
    /// most Slack recommends (design: 參數上限與來源).
    static let archivePageSize = historyLimit.range.upperBound
    /// History pages read at most per call (10000 top-level messages at
    /// `archivePageSize`): about 18 s of history requests at the default
    /// 350 ms pacing. Only history pages count here; `archiveRequestBudget`
    /// bounds them together with the replies and the name lookups. Our own
    /// choice, without a measurement behind it; `complete` is false when
    /// it stopped the walk above its lower bound, and the manifest records
    /// where the next call continues; when it stopped only the listing of
    /// the lookback window, `lookback_complete` is false instead.
    static let archiveHistoryMaxPages = 50

    static let archiveTools: [Tool] = [
        tool("archive_conversation_to_markdown",
             description: """
             Write a conversation into markdown files, one per local day: \
             <output_dir>/<team_id>/<conversation_id>/<YYYY-MM-DD>.md. Each file starts with YAML frontmatter \
             (team_id, conversation_id, date, utc_offset) and holds one block per message: <!-- msg:<ts> -->, a \
             header **HH:mm sender**： (a thread reply adds ↳ thread:<parent_ts>), and the text with Slack markup \
             turned into markdown. The sender is 我 for your own messages, else the user's display name, \
             Bot <bot_id> or User <user_id>. Replies of the thread parents written in this call are fetched and \
             written in the file of their own day. Attached files are written as [file: name](permalink) and never \
             downloaded. A day file that already exists is merged by ts: its blocks are kept as they are, a \
             message archived again keeps the block archived first (an edited message its archived text, a \
             renamed sender the archived name), and only a message not yet in the file is inserted, in ts \
             order; a file with nothing new is left byte-identical. Directories are created owner-only (0700), \
             day files 0600. \
             A manifest.json next to the day files records the newest top-level ts archived, the newest reply ts \
             of each thread parent inside the lookback window or not yet read to its end, the time of the last run \
             and its counts, never message text or names. Without after_ts or since_date only messages newer than \
             the manifest's newest \
             ts are written (the whole history when there is no manifest), and the thread parents archived in the \
             last thread_lookback_days days are listed again so that a parent whose latest reply is newer than \
             the recorded one gets its replies fetched, starting after that reply; older threads are not \
             checked, nor is a parent listed there whose block is not in its day file (one an earlier call with \
             since_date or after_ts started after), so the lookback fetches no replies of a parent missing from the \
             archive; a reply also sent to the conversation is archived with its top-level messages. A manifest that \
             cannot be read or was not written for this conversation refuses the call; move it aside to start \
             over. At most \(archiveHistoryMaxPages) pages of \(archivePageSize) top-level \
             messages, and \(SlackWebClient.repliesMaxPages) pages of \(SlackWebClient.repliesPageSize) replies per \
             thread, are read per call, and at most \(archiveRequestBudget) Slack requests are made, history pages, \
             reply pages and name lookups together, except that a call does not stop there before it has moved the \
             archive forward, and still looks up the names of the messages it has read, up to about \
             \(ArchiveRequestBudget.namesPastLimit) requests more (a mentioned user not looked up by then is \
             written as @<user_id>); \
             complete is false when messages were left out, by these limits or because \
             Slack said it had more without giving a cursor to read them, so call again until it is true, unless \
             stopped_reason is no_progress: that call wrote nothing and moved nothing forward, so the same call \
             again will not help while Slack keeps answering that way. stopped_reason request_budget means the \
             request limit stopped the call; a note says how to go on, and complete is true when only thread \
             parents of the lookback window were left unchecked. Listing \
             the lookback window counts in the same page limit but does not by itself make complete \
             false: every result has lookback_complete, false when the call did not list down to the start of the \
             window, and when complete is true a note then says that the thread parents in the rest of the window \
             were not checked for new replies and that a smaller thread_lookback_days lists fewer messages. A \
             walk stopped before the manifest's newest ts (or the oldest message, on a first archive) is \
             recorded in the manifest as a continuation: the next call without after_ts or since_date first \
             continues it below the oldest message it wrote, and the newest ts moves, to the top of that walk, \
             only once it gets there; messages newer than that are read by the call after. A thread cut the same \
             way is recorded too, and every later call continues it after its newest reply recorded, also when its \
             parent is older than the lookback window. after_ts and since_date read their own range, from the newest \
             message down to that bound, and do not continue or change the continuation above. They move the newest \
             ts only when their bound is at or before it, once their walk gets there, and not while a continuation \
             is recorded. A range stopped before its bound is recorded in the manifest with that bound, replacing a \
             range recorded with another; the next call with the same after_ts or since_date continues it below the \
             oldest message it wrote, the calls after read only messages newer than the newest it wrote, and once \
             one gets there and no thread is left to continue the range is dropped; a range read to its bound \
             in one call is recorded too when a thread is left to continue. Calls without after_ts and since_date, \
             or with another bound whose walk gets to it and leaves no thread to continue, leave a recorded range \
             as it is. One archive of a conversation into an \
             output_dir runs at a time, across server processes \
             too: a call made while another runs is an error and writes nothing. When Slack keeps rate limiting \
             after the client's retries, or asks for a wait over \(SlackWebClient.maxRetryAfterSeconds) s, the call stops early and is not an error: the day files written so far \
             stay, the manifest's newest ts does not move, the point to continue below is recorded when the walk \
             stopped above its lower bound, each thread read in this call is recorded with the newest reply \
             written, and the result has complete false, stopped_reason \
             rate_limited, retry_after_seconds and a note; calling again later continues from there, or reads the \
             same range again when nothing was recorded, and keeps the blocks already written as they are. Any \
             other Slack or network error, or cancelling the call, is an error result; what was read before it is \
             written and recorded the same way, without another request, so calling again after a cancelled call \
             goes on. A message or reply is written only once the names of its sender and of the users it mentions are \
             looked up, a request each, mentioned users only as far as the request limit above allows. While it \
             runs, this server remembers the names found for a message a call was stopped at before that, and the \
             next calls look up only the others for it. It also remembers each thread of the lookback window that, \
             read to its end, held nothing newer than the reply recorded although its latest_reply says so, and \
             does not ask for it again while both stay the same. Both are forgotten once a call ends without an \
             error or a rate limit. Calls always cancelled among the lookups of one message get no further when \
             none of them finds another name, or when each goes to a server just started. A file that \
             cannot be read or written is an error result too: what was written stays, but messages read and not \
             recorded yet are read again. In each case the message says how many messages were written and whether \
             the next call continues from there or reads the same range again. \
             Returns the day files changed (relative to output_dir) and message counts, never message text, and a \
             warning when the archive is inside a git work tree, where it could be committed by accident.
             """,
             properties: workspaceProperty.merging([
                 "conversation_id": prop("string", "The conversation's id, such as C0123ABCD, from list_conversations."),
                 "output_dir": prop("string", """
                     Absolute path of the directory to write under, created owner-only when missing. A relative path \
                     or ~ is refused, and so is a path in, or linked into, a .claude directory, whose .md files \
                     Claude Code may load as instructions.
                     """),
                 "after_ts": prop("string", """
                     Only messages after this Slack timestamp, written as a string such as "1730000000.000100". \
                     Takes precedence over since_date.
                     """),
                 "since_date": prop("string", """
                     Only messages from this local date on, written YYYY-MM-DD; the day starts at midnight at \
                     utc_offset.
                     """),
                 "utc_offset": prop("string", """
                     The offset for the files' dates and times: +HH:MM or -HH:MM, at most 18:00 either way, such as \
                     "+08:00". Defaults to the offset the conversation's day files in output_dir were written with, \
                     or, when there are none, to the server's offset at the time of the call, so it can be left out \
                     when an archive is continued. Day files written with another offset than the one given are not \
                     merged into: the call is refused.
                     """),
                 "thread_lookback_days": integerProp(threadLookbackDays, """
                     How many days back thread parents are checked again for new replies.
                     """),
             ]) { $1 },
             required: ["conversation_id", "output_dir"]),
    ]

    func archiveConversation(_ arguments: [String: Value]) async -> CallTool.Result {
        let localOffset = SlackDayFile.formatOffset(localOffsetSeconds())
        let start = now()
        let removals = archiveMemory.removals
        return await checked(arguments, { args throws(ToolFailure) in
            try Self.archiveArguments(args)
        }) { parsed, selection in
            let directory = try ArchiveDirectory(outputDir: parsed.outputDir, teamID: selection.workspace.teamID,
                                                 conversationID: parsed.conversationID)
            // Refusals that need no lock come first, so they create nothing.
            _ = try directory.preflight(utcOffset: parsed.utcOffset, fallback: localOffset)
            return try await ArchiveLock.holding(directory) {
                // Again under the lock: a run that ended meanwhile may have
                // written the first day files, or some at another offset.
                let offset = try directory.preflight(utcOffset: parsed.utcOffset, fallback: localOffset)
                let archiver = ConversationArchiver(client: client, selection: selection,
                                                    request: parsed.request(utcOffset: offset),
                                                    maxPages: archiveMaxPages, requestBudget: archiveRequestBudget,
                                                    now: start, memory: archiveMemory, removals: removals)
                var summary = try await archiver.run(in: directory)
                summary.warning = directory.gitWorkTreeWarning
                return ToolResult.json(summary)
            }
        }
    }
}

/// One archive call, with the conversation's `ArchiveLock` held: reads the
/// manifest, then the history newest first by cursor within
/// `ArchiveScope`, the replies of each thread parent written and of each
/// parent in the lookback window with a newer reply whose block is in its
/// day file, then the replies of
/// each thread the manifest lists as unfinished that the walk did not
/// fetch, and the names of senders and mentioned users (`users.info`, once
/// per user per call); merges each page and each such thread into the day
/// files, and records it in the manifest, before reading the next. A walk
/// stopped before its lower bound, by the page limit, the request budget
/// or an error, is recorded as the manifest's `continuation` (its `range`,
/// with `after_ts` or `since_date`), so the next such call continues below
/// the oldest message written instead of reading the same newest pages
/// again (spec: "Incremental archive and manifest").
struct ConversationArchiver {
    let client: SlackWebClient
    let selection: ResolvedWorkspace
    let request: ArchiveRequest
    let maxPages: Int
    /// Slack requests made at most (`ArchiveRequestBudget`).
    let requestBudget: Int
    /// The start of the call: the end of the lookback window, and the run
    /// time the manifest records.
    let now: Date
    /// What earlier calls that were stopped left, and where this one leaves
    /// it (spec: "Work remembered between calls").
    let memory: ArchiveMemory
    /// `memory.removals` at the start of the call.
    let removals: Int

    /// The result: paths and counts, never message text, sender names or
    /// file names.
    struct Summary: Encodable, Equatable {
        let team_id: String
        let conversation_id: String
        let utc_offset: String
        /// Day files created or with a message inserted, relative to
        /// `output_dir`; a file whose messages all had blocks is unchanged
        /// and not listed.
        var files: [String] = []
        /// Top-level messages and thread replies this call archived: merged
        /// into their day files, one whose block was already there and was
        /// left as it was included.
        var top_level_messages = 0
        var thread_replies = 0
        /// Messages that had no block in their day file before: the ones
        /// this call wrote.
        var new_messages = 0
        /// Messages not written because their ts is not a Slack timestamp.
        var skipped_messages = 0
        /// False when the page limit, the request budget, or Slack's
        /// `has_more` without a next cursor, stopped the history walk above
        /// its lower bound, a rate limit stopped the call, a thread had more replies than one walk
        /// reads or Slack said so without a cursor (and so is still
        /// unfinished), or the call finished an unfinished walk or range and
        /// so did not look for messages newer than it. A walk that wrote
        /// every message above its bound and was then stopped by the page
        /// limit or the budget inside the lookback window leaves it true
        /// (spec: "Incremental archive and manifest"); `lookback_complete`
        /// tells.
        var complete = true
        /// True when the walk listed everything down to the start of the
        /// lookback window, or down to its lower bound when the window
        /// starts later or is 0 days; false when the page limit, the
        /// request budget or Slack's `has_more` without a next cursor
        /// stopped it first, above its bound or inside the window, or a rate
        /// limit stopped it.
        var lookback_complete = false
        /// Why the run stopped early; absent when it did not.
        enum StopReason: String, Encodable {
            /// Slack kept rate limiting after the client's retries, or asked
            /// for a longer wait than the client makes.
            case rate_limited
            /// The call used up its request budget (`ArchiveRequestBudget`).
            case request_budget
            /// The call is not complete, yet wrote nothing and moved nothing
            /// the next call would continue from.
            case no_progress
        }

        var stopped_reason: StopReason?
        /// With `rate_limited`: the wait Slack last asked for.
        var retry_after_seconds: Int?
        /// With `stopped_reason`: how many messages were written and how
        /// to resume. On a complete run whose `lookback_complete` is false:
        /// that the thread parents in the rest of the window were not
        /// checked, and that a smaller `thread_lookback_days` lists fewer
        /// messages. Absent otherwise.
        var note: String?
        /// When the archive is inside a git work tree: which, and that git
        /// should ignore it (`ArchiveDirectory.gitWorkTreeWarning`). Set on
        /// every result that is not an error; absent otherwise.
        var warning: String?

        mutating func stopRateLimited(retryAfterSeconds seconds: Int) {
            complete = false
            stopped_reason = .rate_limited
            retry_after_seconds = seconds
            let reason = seconds > SlackWebClient.maxRetryAfterSeconds
                ? "Slack rate limited this workspace and asked for a longer wait than the "
                    + "\(SlackWebClient.maxRetryAfterSeconds) s the client waits before it retries"
                : "Slack kept rate limiting this workspace after the client's retries"
            note = reason + ", so the run stopped early "
                + "with \(Self.messages(new_messages)) written. The manifest's newest ts did "
                + "not move: calling the tool again, after retry_after_seconds, continues where the manifest records "
                + "this walk stopped, or reads the same range again when nothing was recorded, and leaves the blocks "
                + "already written as they are."
        }

        /// The note of a complete run whose walk the page limit stopped
        /// inside the lookback window; nothing for any other run.
        mutating func noteUnlistedWindow() {
            guard complete, !lookback_complete else { return }
            note = "All new messages were written, but the page limit stopped this call before it had listed the "
                + "whole lookback window, so the thread parents in the rest of the window were not checked for new "
                + "replies. A smaller thread_lookback_days lists fewer messages."
        }
    }

    private var credential: SlackCredential { selection.credential }

    /// What one run carries from page to page.
    private struct Progress {
        var summary: Summary
        var changed: Set<String> = []
        var names = DirectMessageNames(limit: .max)
        /// What stopped calls found, for the next call if this one is
        /// stopped too.
        var remembered: ArchiveMemory.Entry
        var seen: Set<String> = []
        /// Per thread parent, the newest reply ts archived.
        var replyBookmarks: [String: String]
        /// The newest and oldest top-level ts this walk wrote, counting a
        /// message only once its page was written and, for a thread
        /// parent, its replies were read, so that a walk stopped part way
        /// continues at a message whose thread is complete.
        var walkNewest: String?
        var walkOldest: String?
        /// Slack lists newest first, so a listed message that is not
        /// written (below the bound) means every newer one was listed.
        var reachedBound = false
        /// Parents whose replies this run fetched.
        var fetched: Set<String> = []
        /// Parents whose replies the reply page limit cut: the manifest's
        /// list, plus the threads cut in this run, less those finished.
        var unfinished: Set<String>
        /// `replyBookmarks` and `unfinished` as of the last batch merged
        /// into the day files, so that every reply they count is written:
        /// what a stopped run records.
        var writtenBookmarks: [String: String]
        var writtenUnfinished: Set<String>
        var budget: ArchiveRequestBudget
        /// Whether the budget kept the run from something it still had to
        /// do: a page, a message, a thread, or the rest of a thread.
        var budgetStopped = false
        /// The manifest as it is on disk, and whether this run wrote it.
        var saved: ArchiveManifest?
        var hasSaved = false
        /// Per day, the ts of the blocks in its file, read once per run when
        /// a parent listed for the lookback window is checked, and kept
        /// current as the run writes that day.
        var dayAnchors: [String: Set<String>] = [:]

        /// What `user` is called in the message `ts`: this call's lookup,
        /// else the one of a stopped call, which counts for that message only.
        func knownName(of user: String, in ts: String) -> DirectMessageNames.Name? {
            names.known(user) ?? remembered.names[ts]?[user]
        }

        /// Keeps the names known of `users` for the message `ts`, whose
        /// other lookups were stopped; without any, what was kept stays.
        mutating func rememberNames(of users: [String], for ts: String) {
            let known = users.compactMap { user in knownName(of: user, in: ts).map { (user, $0) } }
            guard !known.isEmpty else { return }
            remembered.names[ts] = Dictionary(known) { first, _ in first }
        }

        /// Records a batch merged into the day files: its top-level ts, and
        /// the threads read up to now, whose replies it held.
        mutating func wrote(_ topLevel: [String]) {
            for ts in topLevel {
                walkNewest = ArchiveScope.newer(walkNewest, ts)
                walkOldest = ArchiveScope.older(walkOldest, ts)
            }
            writtenBookmarks = replyBookmarks
            writtenUnfinished = unfinished
        }
    }

    /// The run. The caller holds the conversation's archive lock, and found
    /// `request`'s offset with `directory.preflight` under it. The page
    /// limit and the request budget end it the ordinary way, with everything
    /// it read written and recorded. An error ends it part way (spec:
    /// "Archive concurrency and partial progress"): a rate limit the client
    /// gave up on with a result that is not an error, any other error thrown
    /// on, with what is kept (`ArchiveInterrupted`). Either way every page
    /// merged before stays written, and the manifest is what `save` last
    /// wrote, the same a process killed there leaves:
    /// - `newest_ts` does not move, because Slack lists newest first and
    ///   the unread range below the written messages would be skipped;
    /// - the manifest records the continuation (or the range's) below the
    ///   oldest top-level message written, and is written only when one of
    ///   them or a thread's record moved, so a stop that wrote nothing
    ///   to continue from leaves it byte-identical;
    /// - each thread whose replies were written before the stop is recorded
    ///   with the newest one written, and as unfinished when some are left
    ///   (spec: "Thread replies and lookback"). The walk continues below the
    ///   oldest message written, so a cut parent above that is not listed
    ///   again and nothing else would bring the rest of its replies back;
    ///   and a call that is always stopped at the same request would
    ///   otherwise read the same threads of the lookback window every time;
    /// - `last_run` describes this run when the manifest is written.
    /// `memory` takes what a stopped run found and could not write; a run
    /// that ends the ordinary way clears it.
    func run(in directory: ArchiveDirectory) async throws -> Summary {
        let previous = try directory.readManifest()
        let scope = ArchiveScope(request: request, manifest: previous, now: now)
        let key = ArchiveMemory.Key(teamID: directory.teamID, userID: selection.workspace.userID,
                                    conversationID: directory.conversationID, outputDir: directory.outputDir.path)
        let bookmarks = previous?.newest_reply_ts ?? [:]
        let unfinished = Set(previous?.unfinished_threads ?? [])
        var progress = Progress(summary: Summary(team_id: directory.teamID, conversation_id: request.conversationID,
                                                 utc_offset: request.utcOffset),
                                remembered: memory.recall(key),
                                replyBookmarks: bookmarks, unfinished: unfinished,
                                writtenBookmarks: bookmarks, writtenUnfinished: unfinished,
                                budget: ArchiveRequestBudget(limit: requestBudget), saved: previous)
        do {
            try await walk(scope, previous: previous, into: directory, progress: &progress)
            try await continueThreads(scope, previous: previous, into: directory, progress: &progress)
        } catch SlackError.rateLimited(let seconds) {
            progress.summary.files = progress.changed.sorted()
            progress.summary.stopRateLimited(retryAfterSeconds: seconds)
            memory.store(progress.remembered, for: key, since: removals)
            return progress.summary
        } catch {
            memory.store(progress.remembered, for: key, since: removals)
            throw Self.interrupted(by: error, progress: progress, previous: previous)
        }
        // A finished continuation looked for nothing newer than its top.
        if scope.continuation != nil, progress.reachedBound { progress.summary.complete = false }
        if !progress.unfinished.isEmpty { progress.summary.complete = false }
        progress.summary.files = progress.changed.sorted()
        let manifest = manifest(scope: scope, progress: progress, previous: previous)
        if !progress.summary.complete, progress.summary.new_messages == 0, manifest.movesNothing(beyond: previous) {
            progress.summary.stopNoProgress()
        } else if progress.budgetStopped {
            progress.summary.stopRequestBudget(limit: requestBudget)
        } else {
            progress.summary.noteUnlistedWindow()
        }
        do {
            try directory.writeManifest(manifest)
        } catch {
            memory.store(progress.remembered, for: key, since: removals)
            throw Self.interrupted(by: error, progress: progress, previous: previous)
        }
        memory.store(.init(), for: key, since: removals)
        return progress.summary
    }

    /// `error`, one from a file included, with what the run archived before
    /// it, when that is anything.
    private static func interrupted(by error: any Error, progress: Progress,
                                    previous: ArchiveManifest?) -> any Error {
        let recorded = progress.saved.map { !$0.movesNothing(beyond: previous) } ?? false
        return ArchiveInterrupted(cause: error, written: progress.summary.new_messages, recorded: recorded) ?? error
    }

    /// Reads the history newest first by cursor within `scope`, and merges
    /// each page into the day files, and saves the manifest, before reading
    /// the next. The names a message needs are looked up as it is read, so
    /// writing needs no request. An error on a message, such as a rate
    /// limit on a thread's replies, ends the page there: the messages and
    /// replies before it, that parent included, are still written, also
    /// after a cancellation, when nothing more may be sent; then the error
    /// is thrown on. A message whose names cannot be looked up is not
    /// written: it is written only with its sender's name. A continued walk lists only below the
    /// continuation's `below_ts`. The page limit and the request budget make
    /// the call incomplete only when they stop the walk above its bound;
    /// stopping it inside the lookback window leaves `lookback_complete`
    /// false and nothing else. The budget also stops it between two messages
    /// of a page: those before are written, and the next call lists the
    /// others again. Slack's `has_more` without a next cursor stops the
    /// walk the same way (spec: "Incremental archive and manifest"): the
    /// walk cannot list what Slack left out, so it has not reached its bound
    /// unless it already listed a message below it.
    private func walk(_ scope: ArchiveScope, previous: ArchiveManifest?, into directory: ArchiveDirectory,
                      progress: inout Progress) async throws {
        var cursor: String?
        var pages = 0
        /// Whether Slack has messages the walk did not list: a next cursor,
        /// or `has_more` without one.
        var more = false
        repeat {
            if progress.budget.isUsedUp {
                progress.budgetStopped = true
                break
            }
            let page = try await client.conversationHistory(channel: request.conversationID,
                                                            limit: SlackToolHandler.archivePageSize,
                                                            oldest: scope.listOldest, latest: scope.listLatest,
                                                            cursor: cursor, credential: credential)
            pages += 1
            progress.budget.spend(1)
            var batch: [SlackMessage] = []
            /// The top-level ts of `batch` whose replies, if asked for,
            /// were read; not the parent whose replies could not be read.
            var topLevel: [String] = []
            var stop: (any Error)?
            /// Whether the budget left messages of this page for later.
            var leftOver = false
            messages: for message in page.messages {
                guard SlackDayFile.seconds(ofTS: message.ts) != nil else {
                    progress.summary.skipped_messages += 1
                    continue
                }
                guard progress.seen.insert(message.ts).inserted else { continue }
                let isNew = scope.isWritten(message.ts)
                if !isNew { progress.reachedBound = true }
                // Also when the thread cannot be read now: its next answer
                // is a new one, even if `latest_reply` goes back.
                if progress.remembered.emptyThreads[message.ts] != emptyThread(message, progress) {
                    progress.remembered.emptyThreads[message.ts] = nil
                }
                do {
                    let readsThread = try isNew ? ArchiveScope.isThreadParent(message)
                        : needsReplies(message, scope: scope, in: directory, progress: &progress)
                    let users = isNew ? usersToLookUp(message, progress) : []
                    if readsThread || !users.isEmpty, progress.budget.isUsedUp {
                        leftOver = true
                        break messages
                    }
                    if isNew {
                        try await lookUpNames(for: message, progress: &progress)
                        batch.append(message)
                        progress.budget.movedForward()
                    }
                    if readsThread {
                        let bookmark = progress.replyBookmarks[message.ts]
                        try await readReplies(of: message.ts, into: &batch, progress: &progress)
                        // Read to its end, with nothing newer although its
                        // `latest_reply` says so. The bookmark does not move
                        // to `latest_reply`: that would skip for good a reply
                        // Slack does not return yet.
                        if !isNew, progress.replyBookmarks[message.ts] == bookmark,
                           !progress.unfinished.contains(message.ts) {
                            progress.remembered.emptyThreads[message.ts] = emptyThread(message, progress)
                        }
                    }
                } catch {
                    stop = error
                    break messages
                }
                if isNew { topLevel.append(message.ts) }
            }
            // A file that cannot be written is named even after a `stop`.
            try write(batch, into: directory, progress: &progress)
            progress.wrote(topLevel)
            try save(scope: scope, previous: previous, into: directory, progress: &progress)
            if let stop { throw stop }
            cursor = page.nextCursor
            more = cursor != nil || page.hasMore || leftOver
            if leftOver {
                progress.budgetStopped = true
                break
            }
        } while cursor != nil && pages < maxPages
        if !more {
            progress.reachedBound = true
            progress.summary.lookback_complete = true
            // The last page was saved before this was known; a stop after
            // the walk must not leave it recorded as unfinished.
            try save(scope: scope, previous: previous, into: directory, progress: &progress)
        } else if !progress.reachedBound {
            progress.summary.complete = false
        }
    }

    /// Adds to `batch` the replies of the thread `parent` not yet seen in
    /// this run, oldest first; only those after the reply bookmark when one is recorded
    /// (spec: "Thread replies and lookback"), the parent Slack still
    /// returns first being left out. The bookmark becomes the newest reply
    /// Slack returned (all of them are written now or were before). A
    /// thread longer than one walk, or one whose replies Slack says have
    /// more without a cursor to follow, leaves `complete` false and is
    /// listed as unfinished; its bookmark is then the newest reply read, so
    /// the next run continues after it. A thread read to its end leaves the list.
    /// At most the requests left in the budget are made, and at least one;
    /// a thread that cuts short is listed the same way.
    ///
    /// Each reply's names are looked up before it is added. When a lookup
    /// throws, `batch` holds the replies before that one and the thread is
    /// left as cut after them, so that a thread with more senders than one
    /// call gets to look up is still archived over successive calls.
    private func readReplies(of parent: String, into batch: inout [SlackMessage], progress: inout Progress) async throws {
        let bookmark = progress.replyBookmarks[parent]
        let wasUnfinished = progress.unfinished.contains(parent)
        let maxPages = progress.budget.replyPages
        let thread = try await client.conversationReplies(channel: request.conversationID, ts: parent,
                                                          oldest: bookmark, maxPages: maxPages,
                                                          credential: credential)
        progress.budget.spend(thread.pagesRead)
        progress.fetched.insert(parent)
        let replies = thread.messages.filter { $0.ts != parent && SlackDayFile.seconds(ofTS: $0.ts) != nil }
            .sorted { SlackDayFile.precedes($0.ts, $1.ts) }
        progress.summary.skipped_messages += thread.messages.filter { $0.ts != parent }.count - replies.count
        progress.budget.awaitSenders(replies.filter { !progress.seen.contains($0.ts) }.compactMap { reply in
            namedSender(reply).flatMap { progress.knownName(of: $0, in: reply.ts) == nil ? $0 : nil }
        })
        for reply in replies {
            if !progress.seen.contains(reply.ts) {
                do {
                    try await lookUpNames(for: reply, progress: &progress)
                } catch {
                    if progress.replyBookmarks[parent] != bookmark { progress.unfinished.insert(parent) }
                    throw error
                }
                progress.seen.insert(reply.ts)
                batch.append(reply)
            }
            progress.replyBookmarks[parent] = ArchiveScope.newer(progress.replyBookmarks[parent], reply.ts)
        }
        if thread.hasMore {
            progress.summary.complete = false
            progress.unfinished.insert(parent)
            if thread.pagesRead == maxPages, maxPages < SlackWebClient.repliesMaxPages { progress.budgetStopped = true }
        } else {
            progress.unfinished.remove(parent)
        }
        if progress.replyBookmarks[parent] != bookmark || progress.unfinished.contains(parent) != wasUnfinished {
            progress.budget.movedForward()
        }
    }

    /// Continues each thread the manifest lists as unfinished, oldest first,
    /// that the walk did not fetch, whatever the parent's age and the
    /// lookback window (spec: "Thread replies and lookback"): its replies
    /// after its bookmark are written into the day files of their own days,
    /// and recorded, one thread at a time, until the budget is used up, but
    /// at least until one has moved when the walk wrote no new message; the
    /// parent is not written again. An error is thrown on once the replies
    /// before it are written, as in the walk.
    /// Spec silent, chosen: a thread Slack answers `thread_not_found` for (its
    /// parent deleted, or removed by a retention policy) has no replies
    /// left to write, so it leaves the list instead of failing every later
    /// call.
    private func continueThreads(_ scope: ArchiveScope, previous: ArchiveManifest?, into directory: ArchiveDirectory,
                                 progress: inout Progress) async throws {
        // A range read again may use up every call's budget without a new
        // message, and with another bound each time its record changes all
        // the same; one thread is continued then too.
        if progress.summary.new_messages == 0 { progress.budget.movedNothing() }
        for parent in previous?.unfinished_threads ?? [] where !progress.fetched.contains(parent) {
            if progress.budget.isUsedUp {
                progress.budgetStopped = true
                return
            }
            var replies: [SlackMessage] = []
            var stop: (any Error)?
            do {
                try await readReplies(of: parent, into: &replies, progress: &progress)
            } catch SlackError.slackError(let code) where code == "thread_not_found" {
                progress.budget.spend(1)
                progress.budget.movedForward()
                progress.unfinished.remove(parent)
            } catch {
                stop = error
            }
            try write(replies, into: directory, progress: &progress)
            progress.wrote([])
            try save(scope: scope, previous: previous, into: directory, progress: &progress)
            if let stop { throw stop }
        }
    }

    /// Whether a thread parent listed but not written gets its replies
    /// fetched (spec: "Thread replies and lookback"): `scope.needsReplies`
    /// accepts it, and its block is already in its day file, or the
    /// manifest lists its thread as unfinished, and no stopped call found it
    /// empty when asking the same. A parent at or below the
    /// bookmark was not necessarily archived: an earlier call with
    /// `since_date` or `after_ts` may have started after it, and its
    /// replies would be written without their parent.
    private func needsReplies(_ message: SlackMessage, scope: ArchiveScope, in directory: ArchiveDirectory,
                              progress: inout Progress) throws -> Bool {
        guard scope.needsReplies(message, recorded: progress.replyBookmarks[message.ts]) else { return false }
        if progress.unfinished.contains(message.ts) { return true }
        if progress.remembered.emptyThreads[message.ts] != nil { return false }
        let day = SlackDayFile.dayKey(ts: message.ts, offsetSeconds: request.offsetSeconds)
        if let anchors = progress.dayAnchors[day] { return anchors.contains(message.ts) }
        let anchors = try directory.archivedTS(day: day, utcOffset: request.utcOffset)
        progress.dayAnchors[day] = anchors
        return anchors.contains(message.ts)
    }

    /// What asking for the replies of the thread `message` starts would ask
    /// now.
    private func emptyThread(_ message: SlackMessage, _ progress: Progress) -> ArchiveMemory.EmptyThread {
        .init(latestReply: message.latestReply, after: progress.replyBookmarks[message.ts])
    }

    /// Writes the manifest a run that ends here leaves, when it records
    /// something the one on disk does not; a manifest this run already
    /// wrote also has its counts kept current. Compared with the file, not
    /// with the manifest the run started from: a range saved over the
    /// recorded one has to be put back once the walk reaches its bound.
    private func save(scope: ArchiveScope, previous: ArchiveManifest?, into directory: ArchiveDirectory,
                      progress: inout Progress) throws(ToolFailure) {
        let manifest = stoppedManifest(scope: scope, progress: progress, previous: previous)
        guard !manifest.movesNothing(beyond: progress.saved)
                || (progress.hasSaved && manifest.last_run != progress.saved?.last_run) else { return }
        try directory.writeManifest(manifest)
        progress.saved = manifest
        progress.hasSaved = true
    }

    /// The manifest after a run no error stopped. Reply bookmarks are
    /// kept for parents inside this run's window and for unfinished
    /// threads, whatever their age; any other parent is dropped, and a
    /// later run with a wider window has no record of it, so its replies
    /// are fetched once more and only those not yet in the day files are
    /// written.
    private func manifest(scope: ArchiveScope, progress: Progress, previous: ArchiveManifest?) -> ArchiveManifest {
        let unfinished = progress.unfinished
        return ArchiveManifest(
            teamID: progress.summary.team_id, conversationID: progress.summary.conversation_id,
            newestTS: newestTS(scope: scope, progress: progress, previous: previous),
            newestReplyTS: progress.replyBookmarks.filter { scope.isInWindow($0.key) || unfinished.contains($0.key) },
            continuation: continuation(scope: scope, progress: progress, previous: previous,
                                       stopped: !progress.reachedBound),
            range: range(scope: scope, progress: progress, previous: previous, stopped: !progress.reachedBound),
            unfinishedThreads: unfinished.sorted(by: SlackDayFile.precedes),
            lastRun: lastRun(progress.summary))
    }

    /// The manifest a run an error stops at this point leaves (see
    /// `run(in:)`): `newest_ts` stays; the continuation or range records
    /// where the walk stopped; reply bookmarks and unfinished threads are
    /// those of the replies written, kept as in `manifest`, and no recorded
    /// bookmark is dropped.
    private func stoppedManifest(scope: ArchiveScope, progress: Progress,
                                 previous: ArchiveManifest?) -> ArchiveManifest {
        let continuation = continuation(scope: scope, progress: progress, previous: previous, stopped: true)
        let range = range(scope: scope, progress: progress, previous: previous, stopped: true)
        let unfinished = progress.writtenUnfinished
        let bookmarks = progress.writtenBookmarks.filter {
            scope.isInWindow($0.key) || unfinished.contains($0.key) || previous?.newest_reply_ts[$0.key] != nil
        }
        return ArchiveManifest(
            teamID: progress.summary.team_id, conversationID: progress.summary.conversation_id,
            newestTS: scope.bookmark, newestReplyTS: bookmarks, continuation: continuation, range: range,
            unfinishedThreads: unfinished.sorted(by: SlackDayFile.precedes), lastRun: lastRun(progress.summary))
    }

    /// `newest_ts` after a run no error stopped (spec: "Incremental
    /// archive and manifest"). It moves only when the walk reached its
    /// bound: a walk the page limit or the budget stopped above it left a gap below the
    /// messages it wrote, which a moved bookmark would skip for good; that
    /// gap is the continuation instead. Without `after_ts` and `since_date`
    /// it moves to the newest message of the whole walk, a continued one
    /// included. With them it moves only when their lower bound is at or
    /// before it (or there is none), so that every message between the two
    /// was read, and no default continuation is pending, because
    /// `newest_ts` is the lower bound that one still has to reach; it then
    /// moves to the newest message the range has written contiguously from
    /// its lower bound: that of the recorded range it continued, or of the
    /// walk it continued, or of this walk.
    private func newestTS(scope: ArchiveScope, progress: Progress, previous: ArchiveManifest?) -> String? {
        guard progress.reachedBound else { return scope.bookmark }
        let walkTop = ArchiveScope.newer(scope.continuation?.top_ts, progress.walkNewest)
        guard let lower = request.oldest else { return ArchiveScope.newer(scope.bookmark, walkTop) }
        guard previous?.continuation == nil, scope.bookmark.map({ !SlackDayFile.precedes($0, lower) }) ?? true
        else { return scope.bookmark }
        return ArchiveScope.newer(scope.bookmark, ArchiveScope.newer(scope.range?.newest_ts, walkTop))
    }

    /// The unfinished walk the manifest records after this run, or nil.
    /// `after_ts` and `since_date` keep the previous one as it is: their
    /// own walk is recorded in `range`. Otherwise a walk that reached its
    /// bound leaves none, and a stopped one is recorded by `stoppedWalk`.
    private func continuation(scope: ArchiveScope, progress: Progress, previous: ArchiveManifest?,
                              stopped: Bool) -> ArchiveManifest.Continuation? {
        guard request.oldest == nil else { return previous?.continuation }
        return stopped ? stoppedWalk(scope: scope, progress: progress) : nil
    }

    /// The explicit range the manifest records after this run, or nil
    /// (spec: "Incremental archive and manifest"):
    /// - without `after_ts` and `since_date`, the previous one as it is;
    /// - continuing the recorded range of the same lower bound: a stopped
    ///   walk is recorded by `stoppedWalk`, keeping the range's `newest_ts`;
    ///   a continued walk that reached the bound clears its continuation
    ///   and moves `newest_ts` to the continuation's top (nothing newer was
    ///   looked for, so the call is not complete); a walk from the top that
    ///   reached it means the range caught up, and drops the record, or,
    ///   while a cut thread is left, keeps it with its `newest_ts` moved to
    ///   the walk's newest message;
    /// - with another lower bound, or none recorded: a walk stopped before
    ///   its bound after writing something is recorded as a new range,
    ///   replacing the previous one, and so is a walk that reached it while
    ///   a cut thread is left; otherwise the previous one stays. A
    ///   stop after the walk reached its bound does not replace it.
    ///
    /// Without the record while cut threads are left, the next call with
    /// this bound would read the whole range again. The threads finished
    /// meanwhile have no bookmark when they are older than the lookback
    /// window, so it would cut them again, and such calls may never end.
    private func range(scope: ArchiveScope, progress: Progress, previous: ArchiveManifest?,
                       stopped: Bool) -> ArchiveManifest.ExplicitRange? {
        guard let lower = request.oldest else { return previous?.range }
        guard let recorded = scope.range else {
            if !progress.reachedBound, let walk = stoppedWalk(scope: scope, progress: progress) {
                return .init(oldest_ts: lower, newest_ts: nil, continuation: walk)
            }
            if !stopped, progress.reachedBound, !progress.unfinished.isEmpty, let newest = progress.walkNewest {
                return .init(oldest_ts: lower, newest_ts: newest, continuation: nil)
            }
            return previous?.range
        }
        if stopped {
            return .init(oldest_ts: lower, newest_ts: recorded.newest_ts,
                         continuation: stoppedWalk(scope: scope, progress: progress))
        }
        guard let continued = recorded.continuation else {
            guard !progress.unfinished.isEmpty else { return nil }
            return .init(oldest_ts: lower, newest_ts: ArchiveScope.newer(recorded.newest_ts, progress.walkNewest),
                         continuation: nil)
        }
        return .init(oldest_ts: lower,
                     newest_ts: ArchiveScope.newer(recorded.newest_ts,
                                                   ArchiveScope.newer(continued.top_ts, progress.walkNewest)),
                     continuation: nil)
    }

    /// Where a stopped walk continues: from the top of the walk it
    /// continued, or its own newest message, below the oldest message
    /// written. A stopped walk that wrote nothing keeps what was recorded.
    private func stoppedWalk(scope: ArchiveScope, progress: Progress) -> ArchiveManifest.Continuation? {
        guard let top = scope.continuation?.top_ts ?? progress.walkNewest,
              let below = ArchiveScope.older(scope.continuation?.below_ts, progress.walkOldest)
        else { return scope.continuation }
        return .init(top_ts: top, below_ts: below)
    }

    private func lastRun(_ summary: Summary) -> ArchiveManifest.LastRun {
        .init(at: ArchiveManifest.timestamp(now, offsetSeconds: request.offsetSeconds),
              top_level_messages: summary.top_level_messages, thread_replies: summary.thread_replies,
              new_messages: summary.new_messages)
    }

    /// Merges `batch`, whose names are looked up already, into the day files
    /// and counts it in the summary; every message of the batch has a block afterwards,
    /// which `progress.dayAnchors` records for a day it holds.
    private func write(_ batch: [SlackMessage], into directory: ArchiveDirectory,
                       progress: inout Progress) throws {
        guard !batch.isEmpty else { return }
        let archived = batch.map { block(of: $0, progress) }
        try directory.createDirectories()
        let days = SlackDayFile.byDay(archived, offsetSeconds: request.offsetSeconds)
        for day in days.keys.sorted() {
            let messages = days[day] ?? []
            let (didChange, added) = try directory.write(day: day, messages: messages, utcOffset: request.utcOffset)
            progress.summary.new_messages += added.count
            if didChange { progress.changed.insert(directory.relativePath(day: day)) }
            progress.dayAnchors[day]?.formUnion(messages.map(\.ts))
            for message in messages { progress.remembered.names[message.ts] = nil }
        }
        let replies = archived.filter { $0.parentTS != nil }.count
        progress.summary.thread_replies += replies
        progress.summary.top_level_messages += archived.count - replies
    }

    /// `message` as its day file holds it, with the names known for it.
    private func block(of message: SlackMessage, _ progress: Progress) -> ArchivedMessage {
        let name = { (user: String) in progress.knownName(of: user, in: message.ts)?.value }
        return ArchivedMessage(ts: message.ts, parentTS: parentTS(message), sender: sender(message, name),
                               body: SlackMarkup.body(text: message.text, files: message.files ?? [], userName: name))
    }

    /// Looks up the sender of `message` (other than the user) and then the
    /// users it mentions, also when the budget is used up, the mentioned
    /// ones only until `takesMentions` ends: one message can mention
    /// thousands. The sender's lookup never depends on that, because the
    /// block would lack the name for good. A user Slack does not know has no
    /// name; any other failure stops the call, which remembers the names
    /// `message` has by then for the next one.
    private func lookUpNames(for message: SlackMessage, progress: inout Progress) async throws {
        for user in usersToLookUp(message, progress) where progress.names.known(user) == nil {
            guard user == message.user || progress.budget.awaits(user) || progress.budget.takesMentions else { continue }
            progress.budget.spendName(of: user)
            do {
                _ = try await progress.names.name(of: user) {
                    try await client.userInfo(user: user, credential: credential)
                }
            } catch {
                progress.rememberNames(of: namedUsers(message), for: message.ts)
                throw error
            }
        }
    }

    /// The sender of `message`, unless it is the user.
    private func namedSender(_ message: SlackMessage) -> String? {
        message.user.flatMap { $0 != selection.workspace.userID && ToolArguments.isSlackID($0) ? $0 : nil }
    }

    /// The users whose names `message` is written with.
    private func namedUsers(_ message: SlackMessage) -> [String] {
        [namedSender(message)].compactMap { $0 }
            + SlackMarkup.mentionedUsers(message.text ?? "").filter(ToolArguments.isSlackID)
    }

    /// Those of them whose name for `message` is not known yet, a request
    /// each.
    private func usersToLookUp(_ message: SlackMessage, _ progress: Progress) -> [String] {
        namedUsers(message).filter { progress.knownName(of: $0, in: message.ts) == nil }
    }

    /// The parent of a thread reply; a malformed `thread_ts` is not written
    /// into a header, so the message is written as top-level.
    private func parentTS(_ message: SlackMessage) -> String? {
        guard let parent = message.threadTS, parent != message.ts, SlackDayFile.seconds(ofTS: parent) != nil
        else { return nil }
        return parent
    }

    /// spec: `我` for the user's own messages, the display name when known,
    /// `Bot <bot_id>` for a bot message, `User <user_id>` otherwise. Spec
    /// silent, chosen: `Unknown` for a message with neither.
    private func sender(_ message: SlackMessage, _ name: (String) -> String?) -> String {
        if let user = message.user, user == selection.workspace.userID { return "我" }
        if let user = message.user, let name = name(user) { return name }
        if let bot = message.botID, !bot.isEmpty { return "Bot \(bot)" }
        if let user = message.user, !user.isEmpty { return "User \(user)" }
        return "Unknown"
    }
}
