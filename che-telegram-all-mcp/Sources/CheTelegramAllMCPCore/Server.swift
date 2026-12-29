import Foundation
import CheMCPKit
@preconcurrency import TelegramAllLib

/// Format elapsed wall-clock since `start` and emit to stderr with `[startup]`
/// prefix. Used by `CheTelegramAllMCPServer.init` when
/// `CHE_TELEGRAM_LOG_STARTUP=1` to attribute cold-start latency (#29).
///
/// File-scope (not a method) so it does not leak into the public API surface
/// of `CheTelegramAllMCPServer`. stdout is reserved for MCP JSON-RPC traffic;
/// startup logs go strictly to stderr.
internal func logStartupDuration(_ phase: String, since start: DispatchTime) {
    let elapsedNs = DispatchTime.now().uptimeNanoseconds &- start.uptimeNanoseconds
    let seconds = Double(elapsedNs) / 1_000_000_000.0
    fputs(String(format: "[startup] %@=%.3fs\n", phase, seconds), stderr)
}

/// Decide whether `CheTelegramAllMCPServer.init` should emit startup timing
/// lines. Pure function — takes the env dictionary explicitly so unit tests
/// can pin the truthy contract without touching `ProcessInfo`.
///
/// Strict `== "1"` (no `"true"` / `"yes"` / `"TRUE"` aliases): matches the
/// help text exactly + avoids surprising behavior from typos like `=truee`
/// silently disabling logging. The verify-29 audit confirmed that loosening
/// this would force re-coordination across help text and Claude Code env
/// docs.
internal func shouldLogStartup(env: [String: String]) -> Bool {
    return env["CHE_TELEGRAM_LOG_STARTUP"] == "1"
}

public final class CheTelegramAllMCPServer: Sendable {
    private let server: Server
    private let transport: any Transport
    /// How long `run()` waits, once the input has ended, for the answers to
    /// requests already read (#57).
    private let answerTimeout: TimeInterval
    /// The same 30 s as `TDLibLifecycle.closeTimeout` (#57).
    static let defaultAnswerTimeout: TimeInterval = 30
    private let tools: [Tool]
    /// TDLib opens on the first call that needs it and closes after the idle
    /// timeout; nothing is opened or locked at startup (PsychQuant/che-msg#58).
    private let lifecycle: TDLibLifecycle<TDLibClient>
    private let idleTimeout: TimeInterval?
    /// One `logout` at a time (#64, finding 3).
    let logoutGate = LogoutGate()

    private let reader: LocalCacheReading
    /// Tells whether the process that holds TDLib is the resident sync process (#62).
    private let syncHolder: SyncHolder
    private let syncSocket: SyncSocket
    /// Aliases and last-read marks of the accounts (telegram-chat-cache, #100).
    private let chatCache: ChatCacheStore
    /// `CHE_TELEGRAM_ALL_EXPORT_ROOT`, read once at startup: both
    /// `dump_chat_to_markdown` write paths keep `output_path` inside it (#21).
    private let exportRoot: String?
    /// Whether TDLib is synced with Telegram (#63). Lives as long as the
    /// server, so unsynced time survives TDLib being closed and reopened.
    let syncState: TDLibSyncState
    /// How long the call that opens TDLib waits for it to sync (#63; an
    /// estimate, see the telegram-all-sync-health design).
    static let syncWaitTimeout: TimeInterval = 10

    public convenience init() async throws {
        try await self.init(lock: TDLibProcessLock(), idleTimeout: IdleTimeout.fromEnvironment(), chatCache: ChatCacheStore(),
                            exportRoot: ExportRoot.fromEnvironment())
    }

    /// The reader of the database in `directory`, which checks the TDLib version of the sync process while that
    /// process holds TDLib (#62).
    static func localReader(directory: String, syncHolder: SyncHolder) -> LocalTDLibReader {
        LocalTDLibReader(directory: directory, syncProcess: { syncHolder.current() })
    }

    /// `chatCache` has no default: a test that forgets it does not compile, instead of writing to the real
    /// home directory.
    init(lock: sending TDLibProcessLock, idleTimeout: TimeInterval?,
         reader: LocalCacheReading? = nil,
         chatCache: ChatCacheStore,
         syncState: TDLibSyncState = TDLibSyncState(), exportRoot: String? = nil,
         openTDLib: (@Sendable () async throws -> TDLibClient)? = nil,
         transport: any Transport = StdioTransport(),
         answerTimeout: TimeInterval = defaultAnswerTimeout) async throws {
        syncHolder = SyncHolder(cacheDirectory: lock.cacheDirectory)
        syncSocket = SyncSocket(cacheDirectory: lock.cacheDirectory)
        self.reader = reader ?? Self.localReader(directory: TDLibClient.databaseDirectory, syncHolder: syncHolder)
        self.chatCache = chatCache
        self.exportRoot = exportRoot
        self.syncState = syncState
        // Diagnostic hook (#29): when CHE_TELEGRAM_LOG_STARTUP=1, print
        // per-phase wall-clock to stderr so we can attribute the ~10s cold
        // start (TDLib framework load? tools registration? handler wiring?).
        // stderr is safe — MCP stdio uses stdout for JSON-RPC. Default off.
        //
        // Failure-path observability (#29 verify F2): each phase wraps in
        // do/catch so a throw still emits its phase line (with `_FAILED`
        // suffix) before re-throwing. Without this, the diagnostic story
        // only covers the success path — but the user reaching for this
        // env var is exactly the user with a slow init that may be
        // throwing.
        let logStartup = shouldLogStartup(env: ProcessInfo.processInfo.environment)
        let totalStart = DispatchTime.now()

        // TDLib itself opens on first use; its timing is logged then.
        self.idleTimeout = idleTimeout
        lifecycle = TDLibLifecycle(lock: lock, idleTimeout: idleTimeout) {
            // Tests replace the open so that handleToolCall can run with TDLib
            // free without opening a real client (#27).
            if let openTDLib { return try await openTDLib() }
            let tdlibStart = DispatchTime.now()
            do {
                let client = try await TDLibClient(syncState: syncState)
                // Opened on demand, TDLib is still logging in; answering now
                // would report "Not authenticated" for a logged-in account.
                await client.waitForAuthorizationToSettle(timeout: 30)
                // Only the call that opens TDLib waits; an authorized TDLib is
                // usually still catching up with Telegram at this point (#63).
                _ = await client.waitForConnectionReady(timeout: Self.syncWaitTimeout) {
                    syncState.snapshot.isSynced
                }
                if logStartup { logStartupDuration("tdlib_init", since: tdlibStart) }
                return client
            } catch {
                if logStartup { logStartupDuration("tdlib_init_FAILED", since: tdlibStart) }
                throw error
            }
        }

        let toolsStart = DispatchTime.now()
        tools = Self.defineTools()
        if logStartup {
            logStartupDuration("tools_define", since: toolsStart)
        }

        server = Server(
            name: "che-telegram-all-mcp",
            version: CLIBootstrap.version,
            capabilities: .init(tools: .init())
        )

        self.transport = transport
        self.answerTimeout = answerTimeout

        let registerStart = DispatchTime.now()
        await registerHandlers()
        if logStartup {
            logStartupDuration("register_handlers", since: registerStart)
            logStartupDuration("total", since: totalStart)
        }
    }

    public func run() async throws {
        let idleChecks = idleTimeout.map { timeout in
            Task { [lifecycle] in
                let interval = UInt64(min(30, timeout) * 1_000_000_000)
                while !Task.isCancelled {
                    try? await Task.sleep(nanoseconds: interval)
                    await lifecycle.checkIdle()
                }
            }
        }
        // Holds back the end of the input until the requests read before it are
        // answered, for as long as `answerTimeout` (#57).
        let answering = AnsweringTransport(transport, limit: .seconds(answerTimeout))
        do {
            try await server.start(transport: answering)
        } catch {
            idleChecks?.cancel()
            await lifecycle.shutdown()
            throw error
        }
        do {
            try await server.waitUntilFinished()
        } catch {
            fputs("che-telegram-all-mcp: \(error); closing TDLib\n", stderr)
        }
        // Close TDLib here, before returning, rather than leaving it to a
        // deinit that may run on another thread while the process exits.
        idleChecks?.cancel()
        await lifecycle.shutdown()
    }

    /// Whether this process has a TDLib client right now.
    var isTDLibOpen: Bool {
        get async { await lifecycle.isOpen }
    }

    // MARK: - Tool Definitions

    static func defineTools() -> [Tool] {
        [
            // Authentication
            tool("auth_set_parameters",
                 description: "Step 1: Set Telegram API credentials. Get api_id and api_hash from https://my.telegram.org",
                 properties: [
                    "api_id": prop("integer", "Telegram API ID (numeric)"),
                    "api_hash": prop("string", "Telegram API hash (string)"),
                 ],
                 required: ["api_id", "api_hash"]),

            tool("auth_send_phone",
                 description: "Step 2: Send your phone number to start authentication",
                 properties: [
                    "phone_number": prop("string", "Phone number with country code, e.g. +886912345678"),
                 ],
                 required: ["phone_number"]),

            tool("auth_send_code",
                 description: "Step 3: Enter the verification code received via Telegram/SMS",
                 properties: [
                    "code": prop("string", "Verification code"),
                 ],
                 required: ["code"]),

            tool("auth_send_password",
                 description: "Step 3b: Enter 2FA password (only if two-step verification is enabled)",
                 properties: [
                    "password": prop("string", "Two-step verification password"),
                 ],
                 required: ["password"]),

            tool("auth_status",
                 description: "Check current authentication status. Returns {state, next_step, last_error, keychain_lookup, connection_state, unsynced_seconds, sync_stalled} where next_step describes what to call next (null when ready and not stalled), last_error reports any auto-fire failure, keychain_lookup is null unless TDLib waits for the phone number or the 2FA password and the last Keychain lookup for it found nothing ({credential, outcome}: not_stored, timed_out or unavailable; never the value), connection_state is TDLib's last connection state, unsynced_seconds counts time open without syncing, and sync_stalled is true when TDLib is logged in and has been updating for 120 s without finishing (time offline does not count; the session was likely invalidated). When stalled, next_step points to logout: ask the user before calling it. While the resident sync process (telegram-all sync run) holds TDLib, the answer comes from its state file and has sync_process {pid, status, heartbeat_age_seconds, running}; running false means its heartbeat is too old for the rest to be current.",
                 properties: [:], required: []),

            tool("auth_run",
                 description: "Drive the authentication state machine by one step. Call repeatedly with optional args until state == 'ready'. Takes each value from the caller's argument, then the environment (TELEGRAM_API_ID/HASH, TELEGRAM_PHONE, TELEGRAM_2FA_PASSWORD), then, for the phone number and the 2FA password only, the Keychain item the plugin README sets up; otherwise returns next_step.required_args identifying what to provide. SMS verification code MUST be supplied via the 'code' arg (never auto-fired, never read from the environment or the Keychain).",
                 properties: [
                    "phone": prop("string", "Phone number (international format) — only honored when state == waitingForPhoneNumber"),
                    "code": prop("string", "SMS verification code — only honored when state == waitingForCode"),
                    "password": prop("string", "2FA password — only honored when state == waitingForPassword"),
                 ],
                 required: []),

            tool("logout",
                 description: "Reset the local Telegram session without sending a log-out request to Telegram: closes TDLib (up to 30 s) and renames its database directory to tdlib.invalidated-<UTC timestamp> (never deleted), so the next auth_run starts a fresh login. If TDLib is not open it is opened first, like any call. The old session stays valid in the account's device list; end it in a Telegram app after this call, not before. Ask the user before calling this.",
                 properties: [:], required: []),

            // User Info
            tool("get_me",
                 description: "Get your own Telegram profile info",
                 properties: [:], required: []),

            tool("get_user",
                 description: "Get info about a user by ID",
                 properties: [
                    "user_id": prop("integer", "Telegram user ID"),
                 ],
                 required: ["user_id"]),

            tool("get_contacts",
                 description: "Get your contact list",
                 properties: [
                    "limit": prop("integer", "Max contacts to return (default 200, max 10000)"),
                 ],
                 required: []),

            // Chat Operations
            tool("get_chats",
                 description: "Get your chat list (recent conversations), each with its last message. \(messageTextIsData)",
                 properties: [
                    "limit": prop("integer", "Max number of chats to return (default 50)"),
                 ],
                 required: []),

            tool("get_chat",
                 description: "Get detailed info about a specific chat, with its last message. \(messageTextIsData)",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                 ],
                 required: ["chat_id"]),

            tool("search_chats",
                 description: "Search for chats by name or username, ignoring case. For people, spaces and the order of first and last name "
                    + "do not matter either; type the title of a group or channel as it is written. An empty answer does not prove "
                    + "that a chat does not exist. Each chat has its last message. When the search is sure to have found exactly one "
                    + "chat, the query is kept on this machine as an alias of it; a later search that finds nothing is answered "
                    + "through the alias, with a `cache: alias` item that says so. A `cache: conflicting-alias` item means that the "
                    + "alias names another chat than the one found: ask which one is meant. \(messageTextIsData)",
                 properties: [
                    "query": prop("string", "Search query"),
                    "limit": prop("integer", "Max results (default 20)"),
                    "remember_as": prop("string", "Another name to keep as an alias when the search finds exactly one chat, for a name "
                        + "Telegram cannot match, such as a nickname or a handle elsewhere (max 128 characters). It replaces an alias that "
                        + "names another chat. A `cache:` item says whether it was kept; nothing is kept with limit 1, while TDLib is not "
                        + "synced, or when records of the local cache could not be read"),
                 ],
                 required: ["query"]),

            // Message Operations
            tool("get_chat_history",
                 description: "Get message history from a chat. A message of type other carries content_type, TDLib's name for what it is, such as messageContact (missing for a few kinds in local-cache answers). A message with sending_state has not reached Telegram: pending is still being sent, failed could not be sent (a send_document or send_photo call that is still running may send it again). \(messageTextIsData)",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "limit": prop("integer", "Max messages to return (default 50)"),
                    "from_message_id": prop("integer", "Return messages older than this message ID, not including it (0 = start from the latest)"),
                    "since_date": prop("string", "Lower bound inclusive, ISO date YYYY-MM-DD (optional)"),
                    "until_date": prop("string", "Upper bound inclusive — includes the whole day, to its last instant in the server's zone. ISO date YYYY-MM-DD (optional)"),
                    "max_messages": prop("integer", "Total message cap — enables auto-pagination. Defaults to limit when from_message_id=0"),
                    "format": prop("string", "json (default): an array of message objects. lines: one line per message, "
                        + "`id time in|out body` (out-pending and out-failed for a message that was not sent), much shorter; a line break in a message is written \\n and a backslash \\\\. "
                        + "In a group the lines name the sender (`Ada Lovelace: hello`) and a first line, `senders: {...}`, "
                        + "maps each name to its id; a colon in a name is written \\:"),
                    "utc_offset": prop("string", "Offset the times of format lines are written in, +HH:MM or -HH:MM "
                        + "(default: the server's current one). Only with format lines; does not affect since_date and until_date"),
                    "since_last_read": prop("boolean", "Return only messages newer than the chat's last-read mark, at most max_messages "
                        + "or limit of them, and move the mark up to the newest one returned (default false). A `cache: last-read` item "
                        + "gives the mark and whether it moved: it stays when more new messages exist than were asked for, when another "
                        + "process holds TDLib, and while TDLib is not synced. Without a mark, the newest messages are returned and set the "
                        + "first one; older ones are not reported. All sessions of the account on this machine share the mark; "
                        + "edits and deletions of older messages are not reported. Not with from_message_id, since_date or until_date"),
                    "allow_gap": prop("boolean", "Only with since_last_read: move the mark to the newest message returned even when older new "
                        + "messages were not returned (default false). For more than one call reads (10000), or to start again from now; the "
                        + "`cache: last-read` item says which messages were left out and how to read them"),
                 ],
                 required: ["chat_id"]),

            tool("send_message",
                 description: "Send a text message to any chat (personal, group, channel). Answers once Telegram "
                    + "reports the send result: the message with status \"sent\" and its final id; an error result "
                    + "when the send failed or the message was deleted before it was sent; status \"unconfirmed\" "
                    + "with the temporary id and a note when no result arrived within timeout_seconds (the message may "
                    + "already have been sent: check the chat before sending again or editing it).",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "text": prop("string", "Message text"),
                    "reply_to_message_id": prop("integer", "Optional: message ID to reply to"),
                    "timeout_seconds": prop("integer", "Optional: how long to wait for the send result, 1 to 1800 (default 60)"),
                 ],
                 required: ["chat_id", "text"]),

            tool("send_document",
                 description: "Send local files from your own account as documents: the original files, not compressed. "
                    + "Paths must be absolute paths to regular files; credential and browser data directories, "
                    + "~/.config, this server's data directory, home-directory credential files (.netrc, "
                    + ".git-credentials, .npmrc, .pypirc) and .env files are refused, and if any path is refused "
                    + "nothing is sent. More than 10 files are sent "
                    + "as albums of up to 10, in order; the caption goes on the first file. Waits for each file's "
                    + "result and reports it per file. A file held back by Telegram's rate limit is sent again after the "
                    + "wait Telegram asks for, when that ends within timeout_seconds, and can arrive after later files; "
                    + "those of one album go together or not at all. A file reported failed was not sent and is not sent "
                    + "after the answer. One reported unconfirmed may have been sent: check the chat before sending "
                    + "it again. Sent files cannot be recalled.",
                 properties: sendFilesProperties(photo: false),
                 required: ["chat_id", "paths"]),

            tool("send_photo",
                 description: "Send local images from your own account as photos, compressed by Telegram unless "
                    + "compress is false (then sent as original files). Every path must be a readable image, or nothing is "
                    + "sent. An image over 10 MB, over 10000 px in width plus height, or with an aspect ratio over 20 "
                    + "is sent as a file instead, noted in its result. Same path rules, grouping, caption and "
                    + "per-file results as send_document. Sent files cannot be recalled.",
                 properties: sendFilesProperties(photo: true),
                 required: ["chat_id", "paths"]),

            tool("edit_message",
                 description: "Edit a message you sent",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "message_id": prop("integer", "Message ID to edit"),
                    "text": prop("string", "New text"),
                 ],
                 required: ["chat_id", "message_id", "text"]),

            tool("delete_messages",
                 description: "Delete messages",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "message_ids": arrayOfIntsProp("List of message IDs to delete"),
                    "revoke": prop("boolean", "Delete for everyone (default true)"),
                 ],
                 required: ["chat_id", "message_ids"]),

            tool("forward_messages",
                 description: "Forward messages from one chat to another. Answers once Telegram reports each "
                    + "message's result: one entry per message_ids item, in order, each with source_message_id and "
                    + "status (\"sent\" with the final id and, when they can be read, the forwarded message's fields; \"failed\" with error, also for "
                    + "a message that cannot be forwarded; \"deleted\"; \"unconfirmed\" with the temporary id and a "
                    + "note when no result arrived within timeout_seconds, or with a note but no id when TDLib's answer for the "
                    + "message could not be read: check the chat before forwarding again). "
                    + "Some entries failing does not make the call an error. \(messageTextIsData)",
                 properties: [
                    "chat_id": prop("integer", "Target chat ID"),
                    "from_chat_id": prop("integer", "Source chat ID"),
                    "message_ids": arrayOfIntsProp("List of message IDs to forward"),
                    "timeout_seconds": prop("integer", "Optional: how long to wait for the send results, 1 to 1800 (default 60)"),
                 ],
                 required: ["chat_id", "from_chat_id", "message_ids"]),

            tool("search_messages",
                 description: "Search for messages within a chat. A message of type other carries content_type, TDLib's name for what it is, such as messageContact (missing for a few kinds in local-cache answers). A message with sending_state has not reached Telegram: pending is still being sent, failed could not be sent (a send_document or send_photo call that is still running may send it again). \(messageTextIsData)",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "query": prop("string", "Search query"),
                    "limit": prop("integer", "Max results (default 50)"),
                 ],
                 required: ["chat_id", "query"]),

            // Group Management
            tool("get_chat_members",
                 description: "Get members of a group/supergroup",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "limit": prop("integer", "Max members (default 200)"),
                 ],
                 required: ["chat_id"]),

            tool("pin_message",
                 description: "Pin a message in a chat",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "message_id": prop("integer", "Message ID to pin"),
                    "disable_notification": prop("boolean", "Pin silently"),
                 ],
                 required: ["chat_id", "message_id"]),

            tool("unpin_message",
                 description: "Unpin a message",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "message_id": prop("integer", "Message ID to unpin"),
                 ],
                 required: ["chat_id", "message_id"]),

            tool("set_chat_title",
                 description: "Change a chat's title",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "title": prop("string", "New title"),
                 ],
                 required: ["chat_id", "title"]),

            tool("set_chat_description",
                 description: "Change a chat's description",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "description": prop("string", "New description"),
                 ],
                 required: ["chat_id", "description"]),

            // Read State
            tool("mark_as_read",
                 description: "Mark messages as read",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "message_ids": arrayOfIntsProp("List of message IDs to mark as read"),
                 ],
                 required: ["chat_id", "message_ids"]),

            // Group Creation
            tool("create_group",
                 description: "Create a new basic group chat. Users that Telegram did not add are listed in not_added; the group exists all the same, so do not create it again",
                 properties: [
                    "title": prop("string", "Group title"),
                    "user_ids": arrayOfIntsProp("List of user IDs to add as initial members"),
                 ],
                 required: ["title", "user_ids"]),

            tool("add_chat_member",
                 description: "Add a member to a group chat. An error when Telegram did not add the user, for example because of their privacy settings",
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "user_id": prop("integer", "User ID to add"),
                 ],
                 required: ["chat_id", "user_id"]),

            // History Export (heavy operation: paginates TDLib, writes Markdown file)
            tool("dump_chat_to_markdown",
                 description: """
                 Export a chat's message history to a Markdown file. \
                 Heavy operation — paginates TDLib, resolves sender names, writes to output_path. \
                 Returns summary metadata (path, message_count, date_range, senders) — does NOT \
                 return Markdown content in the response. Messages that have not reached Telegram, still being \
                 sent or failed, are left out; unsent_messages_skipped says how many when there are any. \
                 Use get_chat_history for quick peeks.
                 """,
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "output_path": prop("string", "Absolute path of the Markdown file to write: must end in .md, contain no '..' component, and lie inside CHE_TELEGRAM_ALL_EXPORT_ROOT when the server sets it. A path in, or linked into, a .claude directory is refused, and so is a file named, or linked to one named, CLAUDE.md, CLAUDE.local.md, AGENTS.md or GEMINI.md (any letter case): AI agents may load them as instructions. An existing file is replaced"),
                    "max_messages": prop("integer", "Upper bound on messages fetched (default 5000)"),
                    "since_date": prop("string", "Lower bound inclusive, ISO date YYYY-MM-DD (optional)"),
                    "until_date": prop("string", "Upper bound inclusive — includes the whole day, to its last instant in the server's zone. ISO date YYYY-MM-DD (optional)"),
                    "self_label": prop("string", "Label for outgoing messages (default \"我\")"),
                 ],
                 required: ["chat_id", "output_path"]),

            // Archive (PsychQuant/che-msg#69): per-day Markdown files and media; manifest only
            tool("archive_chat_to_markdown",
                 description: """
                 Archive a chat incrementally into per-day Markdown files <output_dir>/<chat_id>/YYYY-MM-DD.md \
                 (one block per message, anchored by <!-- msg:<id> -->) and download each message's media into \
                 <output_dir>/<chat_id>/media/<message_id>/. Re-runs merge into the existing files. Returns a \
                 manifest (files, counts, newest_message_id and newest_message_file, complete, bookmark_safe, media results) and never \
                 message text. Advance a stored bookmark to newest_message_id only when bookmark_safe is true. \
                 Messages that have not reached Telegram, still being sent or failed, are left out; \
                 unsent_messages_skipped says how many when there are any, and bookmark_safe is false while \
                 one is still being sent. \
                 While the resident sync process (telegram-all sync run) holds TDLib, that process runs the \
                 archive with the same result; error type sync_process_unavailable means it was cut off, and \
                 calling again is safe. \
                 While another session holds TDLib, or the sync process does not take the request (the source \
                 note says why), it archives from the local cache without media, sender \
                 names, captions, or details of polls, stickers, locations and other messages; \
                 those blocks carry the line <!-- provisional: local-cache --> after their \
                 anchor, and a later call through TDLib over the same range replaces them (upgraded_messages). \
                 Other existing blocks are never rewritten. Day files are owner-only; one \
                 archive per chat directory runs at a time; a day file that is not a regular file (a symbolic \
                 link, FIFO or directory), or that contains a carriage return and would be rewritten, is refused. Saved media carry the \
                 macOS quarantine attribute. The manifest has a warning when the archive is inside a git work \
                 tree, where it could be committed by accident.
                 """,
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "output_dir": prop("string", "Absolute path of the archive root; <chat_id>/ is created under it. A path in, or linked into, a .claude directory is refused: Claude Code may load its .md files as instructions"),
                    "after_message_id": prop("integer", "Bookmark: archive only messages with a larger id (takes precedence over since_date)"),
                    "since_date": prop("string", "First day to archive, YYYY-MM-DD at utc_offset (default: the whole history)"),
                    "utc_offset": prop("string", "Offset that decides each message's day, +HH:MM or -HH:MM, at most 18:00 either way (default: the offset the chat's day files in output_dir were written with, or the server's current offset when there are none). A given offset that differs from the day files' is refused"),
                    "max_media_bytes": prop("integer", "Skip media files larger than this many bytes (default: no limit)"),
                    "retry_media_message_ids": arrayOfIntsProp("Ids of messages whose media download failed before; downloaded again without rewriting day files (ids whose message no longer exists come back in media_gone_ids)"),
                 ],
                 required: ["chat_id", "output_dir"]),

            tool("download_message_media",
                 description: """
                 Download one message's photo, video, document, audio, voice note, video note, animation or \
                 sticker into <output_dir>/<chat_id>/media/<message_id>/ and return message_id, type, path and \
                 size (no message text or caption; path contains the sender's original file name). When the \
                 file is already there it is returned without downloading again. The result has a warning when \
                 the file is inside a git work tree, where it could be committed by accident. While the \
                 resident sync process (telegram-all sync run) holds TDLib, that process downloads the file; \
                 while another session holds it, the answer is tdlib_in_use.
                 """,
                 properties: [
                    "chat_id": prop("integer", "Chat ID"),
                    "message_id": prop("integer", "Message ID"),
                    "output_dir": prop("string", "Absolute path of the archive root. A path in, or linked into, a .claude directory is refused: Claude Code may load its .md files as instructions"),
                 ],
                 required: ["chat_id", "message_id", "output_dir"]),
        ]
    }

    // MARK: - Handler Registration

    private func registerHandlers() async {
        await server.setHandler(for: ListTools.self) { _, _ in
            ListTools.Result(tools: self.tools)
        }

        await server.setHandler(for: CallTool.self) { params, _ in
            await self.handleToolCall(name: params.name, arguments: params.arguments ?? [:])
        }
    }

    // MARK: - Tool Call Dispatch

    func handleToolCall(name: String, arguments args: [String: Value]) async -> CallTool.Result {
        guard tools.contains(where: { $0.name == name }) else {
            return errorResult("Unknown tool: \(name)")
        }
        if let argumentError = preflightArgumentError(name: name, arguments: args) { return argumentError }
        // Taken before TDLib is asked for, so a logout never starts on a
        // client that a running logout is about to discard (#64, finding 3).
        if name == "logout" {
            return await logoutGate.run { await self.callTool(name: name, arguments: args) }
        }
        return withMessageNotice(await callTool(name: name, arguments: args), tool: name)
    }

    /// `handleToolCall` for a tool this server defines.
    private func callTool(name: String, arguments args: [String: Value]) async -> CallTool.Result {
        let tdlib: TDLibClient
        do {
            tdlib = try await lifecycle.beginCall()
        } catch TDLibLifecycle<TDLibClient>.AccessError.heldByAnotherProcess(let pid) {
            return await handleWhileTDLibIsHeld(name: name, arguments: args, holderPid: pid)
        } catch {
            return errorResultFromParse(error)
        }
        // The idle close waits for calls in progress and counts idle time from
        // the end of the last one, so a long export is never cut off.
        let result = await handleWithTDLib(name: name, arguments: args, tdlib: tdlib)
        await lifecycle.endCall()
        // An authorized TDLib that has not synced answers from old data (#63).
        return withSyncNote(result, tool: name, authReady: tdlib.getAuthState() == .ready, snapshot: syncState.snapshot)
    }

    /// Runs `name` against an open TDLib client.
    private func handleWithTDLib(name: String, arguments args: [String: Value],
                                 tdlib: TDLibClient) async -> CallTool.Result {
        do {
            let result: String

            switch name {
            // Authentication
            case "auth_set_parameters":
                guard let apiId = args["api_id"]?.intValue,
                      let apiHash = args["api_hash"]?.stringValue else {
                    return errorResult("api_id and api_hash are required")
                }
                try await tdlib.setParameters(apiId: apiId, apiHash: apiHash)
                result = "{\"status\": \"\(tdlib.getAuthState().rawValue)\", \"next_step\": \"Use auth_send_phone to send your phone number\"}"

            case "auth_send_phone":
                guard let phone = args["phone_number"]?.stringValue else {
                    return errorResult("phone_number is required")
                }
                try await tdlib.sendPhoneNumber(phone)
                result = "{\"status\": \"\(tdlib.getAuthState().rawValue)\", \"next_step\": \"Use auth_send_code with the code you received\"}"

            case "auth_send_code":
                guard let code = args["code"]?.stringValue else {
                    return errorResult("code is required")
                }
                try await tdlib.sendAuthCode(code)
                if tdlib.getAuthState() == .waitingForPassword {
                    // The Keychain first, as in auth_status (#95): an argument passes through the conversation.
                    result = "{\"status\": \"waitingForPassword\", \"next_step\": \"Call auth_status: the 2FA password is read from the Keychain when it is stored there. Use auth_send_password only if the user chooses to type it here\"}"
                } else {
                    result = "{\"status\": \"\(tdlib.getAuthState().rawValue)\"}"
                }

            case "auth_send_password":
                guard let password = args["password"]?.stringValue else {
                    return errorResult("password is required")
                }
                try await tdlib.sendPassword(password)
                result = "{\"status\": \"\(tdlib.getAuthState().rawValue)\"}"

            case "auth_status":
                let auth = tdlib.authStateAndKeychainMiss()
                return authStatusResult(
                    state: auth.state,
                    lastError: tdlib.getLastAutoFireError(),
                    sync: syncState.snapshot,
                    keychainMiss: auth.keychainMiss
                )

            case "auth_run":
                let env = ProcessInfo.processInfo.environment
                let state: TDLibClient.AuthState = tdlib.getAuthState()
                let phoneArg = args["phone"]?.stringValue
                let passwordArg = args["password"]?.stringValue
                // The Keychain is the last source and is read only when needed (#49).
                let needed = authRunKeychainLookup(state: state, phone: phoneArg, password: passwordArg,
                                                   envPhone: env["TELEGRAM_PHONE"],
                                                   envPassword: env["TELEGRAM_2FA_PASSWORD"])
                let stored = if let needed { await tdlib.lookUpKeychainCredential(needed) } else { String?.none }
                // The lookup awaited with no lock: route on the state as it is now.
                let stateNow: TDLibClient.AuthState = needed == nil ? state : tdlib.getAuthState()
                let action = decideAuthRunActionAfterLookup(
                    lookedUp: needed, value: stored, stateNow: stateNow,
                    phone: phoneArg,
                    code: args["code"]?.stringValue,
                    password: passwordArg,
                    envApiId: env["TELEGRAM_API_ID"].flatMap(Int.init),
                    envApiHash: env["TELEGRAM_API_HASH"],
                    envPhone: env["TELEGRAM_PHONE"],
                    envPassword: env["TELEGRAM_2FA_PASSWORD"]
                )
                switch action {
                case .callSetParameters(let apiId, let apiHash):
                    try await tdlib.setParameters(apiId: apiId, apiHash: apiHash)
                case .callSendPhone(let phone):
                    try await tdlib.sendPhoneNumber(phone)
                case .callSendCode(let code):
                    try await tdlib.sendAuthCode(code)
                case .callSendPassword(let password):
                    try await tdlib.sendPassword(password)
                case .noOpReady, .reportClosing, .needsArgs:
                    break
                case .errorClosed:
                    return errorResult("Authentication session is closed. Restart the MCP server to retry.")
                }
                // A phone number or 2FA password from the Keychain may be on its
                // way for the state this step led to: answer once it has been
                // sent, rather than asking the caller for it (#49).
                if tdlib.isSubmittingKeychainCredential {
                    await tdlib.waitForAuthorizationToSettle(timeout: 15)
                }
                let auth = tdlib.authStateAndKeychainMiss()
                return authStatusResult(
                    state: auth.state,
                    lastError: tdlib.getLastAutoFireError(),
                    sync: syncState.snapshot,
                    keychainMiss: auth.keychainMiss
                )

            case "logout":
                // A local reset: no request to Telegram, nothing deleted (#63).
                return await performLocalReset(
                    client: tdlib, directory: URL(fileURLWithPath: TDLibClient.databaseDirectory), now: Date(),
                    discard: { await self.lifecycle.discardClosedClient() }, resetSync: { self.syncState.reset() })

            // User Info
            case "get_me":
                result = try await tdlib.getMe()

            case "get_user":
                let userId = try requiredInt64(args, "user_id")
                result = try await tdlib.getUser(userId: userId)

            case "get_contacts":
                let limit = try parseLimit(args, default: 200)
                result = try await tdlib.getContacts(limit: limit)

            // Chat Operations
            case "get_chats":
                let limit = try parseLimit(args, default: 50)
                result = try await tdlib.getChats(limit: limit)

            case "get_chat":
                let chatId = try requiredInt64(args, "chat_id")
                result = try await tdlib.getChat(chatId: chatId)

            case "search_chats":
                guard let query = args["query"]?.stringValue else {
                    return errorResult("query is required")
                }
                let limit = try parseLimit(args, default: 20)
                let rememberAs = try parseRememberAs(args)
                let (found, synced) = try await syncState.during { try await tdlib.searchChats(query: query, limit: limit) }
                let answer = await searchWithAliases(
                    found, doubt: synced ? nil : "TDLib was not synced with Telegram", query: query, limit: limit, rememberAs: rememberAs,
                    account: { await tdlib.accountUserId().map(self.chatCache.account) },
                    readChat: { "[\(try await tdlib.getChat(chatId: $0))]" })
                return chatSearchResult(ChatSearchAnswer(json: answer.json, incomplete: found.incomplete), cacheNote: answer.note)

            // Message Operations
            case "get_chat_history":
                let parsed = try parseGetChatHistoryArgs(args)
                var (history, synced) = try await syncState.during { try await tdlib.getChatHistory(
                    chatId: parsed.chatId,
                    limit: parsed.limit,
                    fromMessageId: parsed.fromMessageId,
                    maxMessages: parsed.maxMessages,
                    sinceDate: parsed.sinceDate,
                    untilDate: parsed.untilDate
                ) }
                let lastRead = try await lastReadCall(history, parsed) { await tdlib.accountUserId().map(self.chatCache.account) }
                if let lastRead { history = lastRead.json }
                result = try await historyAnswer(history, parsed) {
                    try await tdlib.senderContext(chatId: parsed.chatId, userIds: $0, chatIds: $1)
                }
                if let lastRead {
                    let note = lastRead.finish(answeredBy: .tdlib(synced: synced))
                    return CallTool.Result(content: [.text(result), .text(note)], isError: false)
                }

            case "send_message":
                let ids = try parseSendMessageIds(args)
                guard let text = args["text"]?.stringValue else {
                    return errorResult("text is required")
                }
                let wait = try parseSendWaitSeconds(args)
                result = try await tdlib.sendMessage(chatId: ids.chatId, text: text, replyToMessageId: ids.replyToMessageId,
                                                     timeout: .seconds(wait))

            case "send_document", "send_photo":
                let request = try parseSendFilesArgs(args, photo: name == "send_photo")
                let files = try SendFileCheck.check(request.paths)
                result = try await tdlib.sendFiles(
                    chatId: request.chatId, files: files, kind: request.kind, caption: request.caption,
                    replyToMessageId: request.replyToMessageId, timeout: .seconds(request.timeoutSeconds)
                ).json()

            case "edit_message":
                let ids = try parseChatMessageIds(args)
                guard let text = args["text"]?.stringValue else {
                    return errorResult("text is required")
                }
                result = try await tdlib.editMessage(chatId: ids.chatId, messageId: ids.messageId, text: text)

            case "delete_messages":
                let chatId = try requiredInt64(args, "chat_id")
                let msgIds = try requiredInt64List(args, "message_ids")
                let revoke = args["revoke"]?.boolValue ?? true
                result = try await tdlib.deleteMessages(chatId: chatId, messageIds: msgIds, revoke: revoke)

            case "forward_messages":
                let ids = try parseChatForwardIds(args)
                let msgIds = try requiredInt64List(args, "message_ids")
                let wait = try parseSendWaitSeconds(args)
                result = try await tdlib.forwardMessages(chatId: ids.chatId, fromChatId: ids.fromChatId, messageIds: msgIds,
                                                         timeout: .seconds(wait))

            case "search_messages":
                let chatId = try requiredInt64(args, "chat_id")
                guard let query = args["query"]?.stringValue else {
                    return errorResult("query is required")
                }
                let limit = try parseLimit(args, default: 50)
                result = try await tdlib.searchMessages(chatId: chatId, query: query, limit: limit)

            // Group Management
            case "get_chat_members":
                let chatId = try requiredInt64(args, "chat_id")
                let limit = try parseLimit(args, default: 200)
                result = try await tdlib.getChatMembers(chatId: chatId, limit: limit)

            case "pin_message":
                let ids = try parseChatMessageIds(args)
                let silent = args["disable_notification"]?.boolValue ?? false
                result = try await tdlib.pinMessage(chatId: ids.chatId, messageId: ids.messageId, disableNotification: silent)

            case "unpin_message":
                let ids = try parseChatMessageIds(args)
                result = try await tdlib.unpinMessage(chatId: ids.chatId, messageId: ids.messageId)

            case "set_chat_title":
                let chatId = try requiredInt64(args, "chat_id")
                guard let title = args["title"]?.stringValue else {
                    return errorResult("title is required")
                }
                result = try await tdlib.setChatTitle(chatId: chatId, title: title)

            case "set_chat_description":
                let chatId = try requiredInt64(args, "chat_id")
                guard let desc = args["description"]?.stringValue else {
                    return errorResult("description is required")
                }
                result = try await tdlib.setChatDescription(chatId: chatId, description: desc)

            case "mark_as_read":
                let chatId = try requiredInt64(args, "chat_id")
                let msgIds = try requiredInt64List(args, "message_ids")
                result = try await tdlib.markAsRead(chatId: chatId, messageIds: msgIds)

            // Group Creation
            case "create_group":
                let group = try parseCreateGroupArgs(args)
                result = try await tdlib.createGroup(title: group.title, userIds: group.userIds)

            case "add_chat_member":
                let ids = try parseChatUserIds(args)
                result = try await tdlib.addChatMember(chatId: ids.chatId, userId: ids.userId)

            // History Export
            case "dump_chat_to_markdown":
                let parsed = try parseDumpChatToMarkdownArgs(args)
                result = try await dumpInTDLibMode(parsed, source: tdlib)

            // Archive (#69)
            case "archive_chat_to_markdown":
                let request = try parseArchiveChatArgs(args)
                let archiver = ChatArchiver.tdlib(tdlib, isSynced: { [syncState] in syncState.snapshot.isSynced })
                result = try await archiver.archive(request).manifestJSON()

            case "download_message_media":
                let parsed = try parseDownloadMediaArgs(args)
                result = try await ArchiveMedia.downloadOne(chatId: parsed.chatId, messageId: parsed.messageId,
                                                            outputDir: parsed.outputDir, downloader: tdlib)

            default:
                return errorResult("Unknown tool: \(name)")
            }

            return CallTool.Result(content: [.text(result)], isError: false)

        } catch {
            // A TDLib error with its code and message (#71); see toolErrorResult.
            return toolErrorResult(error)
        }
    }

    /// `dump_chat_to_markdown` in TDLib mode, reading from `source` (the
    /// TDLib client) and keeping `output_path` inside the root the server
    /// read at startup (#21). A seam: tests pass a stand-in for TDLib.
    func dumpInTDLibMode(_ parsed: DumpChatToMarkdownArgs, source: MarkdownExportSource) async throws -> String {
        try await MarkdownExporter(client: source, exportRoot: exportRoot).dumpChatToMarkdown(
            chatId: parsed.chatId,
            outputPath: parsed.outputPath,
            maxMessages: parsed.maxMessages,
            sinceDate: parsed.sinceDate,
            untilDate: parsed.untilDate,
            selfLabel: parsed.selfLabel
        )
    }

    // MARK: - While Another Process Holds TDLib

    /// Routes a call made while another process holds TDLib: the tools in
    /// `localReaderTools` (five reading tools and `archive_chat_to_markdown`) are
    /// answered from TDLib's local cache with a source note, the other read tools
    /// report `local_reader_unsupported`, and every other tool reports
    /// `tdlib_in_use`. When the holder is the sync process (#62), `auth_status` is
    /// answered from the state file, and that process is asked to run an archive
    /// or a media download. Arguments are checked as in TDLib mode.
    private func handleWhileTDLibIsHeld(name: String, arguments args: [String: Value],
                                        holderPid: Int32?) async -> CallTool.Result {
        let holder = TDLibHolder(pid: holderPid, syncProcess: syncHolder.state(ofHolder: holderPid))
        if localReaderUnsupportedTools.contains(name) {
            return localReaderUnsupportedResult(tool: name, holder: holder)
        }
        if name == "auth_status", let syncProcess = holder.syncProcess { return authStatusResult(syncProcess: syncProcess) }
        var notTaken: String?
        do {
            if let syncProcess = holder.syncProcess, let request = try syncRequest(tool: name, arguments: args) {
                switch await handOver(request, to: syncProcess, at: syncSocket) {
                case .done(let result): return result
                case .notTaken(let reason): notTaken = reason
                }
            }
            guard localReaderTools.contains(name) else { return tdlibInUseResult(holder: holder, notTaken: notTaken) }
            let answer: LocalTDLibReader.Result
            var cacheNote: String?
            switch name {
            case "get_chats":
                answer = try reader.getChats(limit: try parseLimit(args, default: 50))
            case "search_chats":
                guard let query = args["query"]?.stringValue else { return errorResult("query is required") }
                let limit = try parseLimit(args, default: 20)
                let rememberAs = try parseRememberAs(args)
                let found = try reader.searchChats(query: query, limit: limit)
                var named: LocalTDLibReader.Result?
                let searched = await searchWithAliases(
                    ChatSearchAnswer(json: found.json, incomplete: nil),
                    doubt: found.undecodableCount == 0 ? nil : "\(found.undecodableCount) records of the local cache could not be read",
                    query: query, limit: limit, rememberAs: rememberAs,
                    account: { found.accountUserId.map(chatCache.account) },
                    readChat: {
                        let chat = try reader.getChat(chatId: $0)
                        // The database is opened again: by now it can be another account's.
                        guard chat.accountUserId == found.accountUserId else { return "[]" }
                        named = chat
                        return chat.json
                    })
                answer = LocalTDLibReader.Result(json: searched.json,
                                                 undecodableCount: found.undecodableCount + (named?.undecodableCount ?? 0),
                                                 freshness: named?.freshness ?? found.freshness)
                cacheNote = searched.note
            case "get_chat_history":
                let parsed = try parseGetChatHistoryArgs(args)
                let history = try reader.getChatHistory(chatId: parsed.chatId, limit: parsed.limit,
                                                        fromMessageId: parsed.fromMessageId, maxMessages: parsed.maxMessages,
                                                        sinceDate: parsed.sinceDate, untilDate: parsed.untilDate)
                let lastRead = try await lastReadCall(history.json, parsed) { history.accountUserId.map(chatCache.account) }
                let text = try await historyAnswer(lastRead?.json ?? history.json, parsed) {
                    try reader.senderContext(chatId: parsed.chatId, userIds: $0, chatIds: $1)
                }
                cacheNote = lastRead?.finish(answeredBy: .localCache)
                answer = LocalTDLibReader.Result(json: text, undecodableCount: history.undecodableCount,
                                                 freshness: history.freshness)
            case "search_messages":
                let chatId = try requiredInt64(args, "chat_id")
                guard let query = args["query"]?.stringValue else { return errorResult("query is required") }
                answer = try reader.searchMessages(chatId: chatId, query: query, limit: try parseLimit(args, default: 50))
            case "archive_chat_to_markdown":
                let request = try parseArchiveChatArgs(args)
                let source = LocalCacheHistorySource(reader: reader)
                let manifest = try await ChatArchiver.localCache(source).archive(request).manifestJSON()
                answer = LocalTDLibReader.Result(json: manifest, undecodableCount: source.undecodableCount,
                                                 freshness: source.freshness)
            default:
                let parsed = try parseDumpChatToMarkdownArgs(args)
                answer = try await reader.dumpChatToMarkdown(chatId: parsed.chatId, outputPath: parsed.outputPath,
                                                             maxMessages: parsed.maxMessages, sinceDate: parsed.sinceDate,
                                                             untilDate: parsed.untilDate, selfLabel: parsed.selfLabel,
                                                             exportRoot: exportRoot)
            }
            return CallTool.Result(content: [
                .text(answer.json),
                // The state now, not the one from before the read: an archive can take long.
                .text(localCacheNote(holderPid: holderPid, syncProcess: syncHolder.state(ofHolder: holderPid), notTaken: notTaken,
                                     result: answer)),
            ] + (cacheNote.map { [.text($0)] } ?? []), isError: false)
        } catch let error as LocalReaderError {
            return localReaderUnavailableResult(error, holder: holder)
        } catch {
            return errorResultFromParse(error)
        }
    }

    // MARK: - Helpers

    private func errorResult(_ message: String) -> CallTool.Result {
        CallTool.Result(content: [.text("Error: \(message)")], isError: true)
    }

    // MARK: - Schema Builder Helpers

    private static func prop(_ type: String, _ description: String) -> Value {
        .object([
            "type": .string(type),
            "description": .string(description)
        ])
    }

    private static func sendFilesProperties(photo: Bool) -> [String: Value] {
        var properties: [String: Value] = [
            "chat_id": prop("integer", "Chat ID"),
            "paths": .object([
                "type": .string("array"),
                "description": .string("Absolute paths of the files to send, in order (1 or more)"),
                "items": .object(["type": .string("string")]),
            ]),
            "caption": prop("string", "Optional: text sent with the first file"),
            "reply_to_message_id": prop("integer", "Optional: message ID the first file replies to"),
            "timeout_seconds": prop("integer", "Optional: how long to wait for the send results, waits for the rate limit included, 1 to 1800 (default 300). Give more for many files"),
        ]
        if photo {
            properties["compress"] = prop("boolean", "Optional: false sends the images as original files (default true)")
        }
        return properties
    }

    private static func arrayOfIntsProp(_ description: String) -> Value {
        let itemSchema: [String: Value] = ["type": .string("integer")]
        return .object([
            "type": .string("array"),
            "description": .string(description),
            "items": .object(itemSchema)
        ])
    }

    private static func tool(
        _ name: String,
        description: String,
        properties: [String: Value],
        required: [String]
    ) -> Tool {
        Tool(
            name: name,
            description: description,
            inputSchema: .object([
                "type": .string("object"),
                "properties": .object(properties),
                "required": .array(required.map { .string($0) })
            ])
        )
    }
}
