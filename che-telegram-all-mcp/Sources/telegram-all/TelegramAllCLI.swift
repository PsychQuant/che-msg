import ArgumentParser
import Foundation
import TelegramAllLib

@main
struct TelegramAll: AsyncParsableCommand {
    static let configuration = CommandConfiguration(
        commandName: "telegram-all",
        abstract: "Telegram personal account CLI (via TDLib)",
        subcommands: [AuthStatus.self, AuthPhone.self, AuthCode.self, AuthPassword.self, Me.self, Chats.self, History.self, Search.self, Send.self, Contacts.self, Sync.self]
    )

    /// `AsyncParsableCommand.main()`, except that the process ends with `ProcessExit.leave` (#57).
    static func main() async {
        do {
            var command = try parseAsRoot()
            if var asyncCommand = command as? AsyncParsableCommand {
                try await asyncCommand.run()
            } else {
                try command.run()
            }
        } catch {
            let code = exitCode(for: error)
            let message = fullMessage(for: error)
            if !message.isEmpty { fputs(message + "\n", code.isSuccess ? stdout : stderr) }
            ProcessExit.leave(status: code.rawValue)
        }
        ProcessExit.leave(status: 0)
    }
}

// MARK: - Shared

extension TelegramAll {
    /// Runs `body` with a TDLib client, opened under the TDLib lock (#61).
    static func withClient<T>(_ body: (TDLibClient) async throws -> T) async throws -> T {
        let env = ProcessInfo.processInfo.environment
        guard env["TELEGRAM_API_ID"] != nil, env["TELEGRAM_API_HASH"] != nil else {
            throw ValidationError(
                "TELEGRAM_API_ID and TELEGRAM_API_HASH environment variables not set.\n"
                + "Get them from https://my.telegram.org"
            )
        }
        return try await withTDLib(body)
    }

    /// Takes the TDLib lock the server takes, opens TDLib, runs `body`, then
    /// closes TDLib and releases the lock (#61). While another process holds
    /// TDLib, prints which one on stderr and exits with status 1 without
    /// opening it. A close that does not finish also exits with status 1,
    /// after `TDLibCommandSession` has said so on stderr.
    static func withTDLib<T>(_ body: (TDLibClient) async throws -> T) async throws -> T {
        do {
            // The CLI never reads the Keychain (#96): see NoKeychainCredentialSource.
            return try await TDLibCommandSession.run(lock: TDLibProcessLock(),
                                                     open: { try await TDLibClient(credentials: NoKeychainCredentialSource()) },
                                                     body: body)
        } catch let held as TDLibCommandSession.Held {
            fputs(held.message + "\n", stderr)
            throw ExitCode.failure
        } catch is TDLibCommandSession.NotClosed {
            throw ExitCode.failure
        }
    }

    static func waitForAuth(_ client: TDLibClient) async throws {
        for _ in 0..<50 {
            if client.getAuthState() == .ready { return }
            try await Task.sleep(nanoseconds: 100_000_000)
        }
        throw ValidationError("Authentication not ready (state: \(client.getAuthState().rawValue)). Run auth flow first.")
    }
}

// MARK: - Auth Command

extension TelegramAll {
    struct AuthStatus: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "auth-status", abstract: "Check authentication status")
        func run() async throws { try await AuthHelper.status() }
    }

    struct AuthPhone: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "auth-phone", abstract: "Send phone number to begin authentication")
        @Argument(help: "Phone number with country code, e.g. +886912345678")
        var phone: String
        func run() async throws { try await AuthHelper.sendPhone(phone) }
    }

    struct AuthCode: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "auth-code", abstract: "Submit verification code")
        @Argument(help: "Verification code received in Telegram")
        var code: String
        func run() async throws { try await AuthHelper.sendCode(code) }
    }

    struct AuthPassword: AsyncParsableCommand {
        static let configuration = CommandConfiguration(commandName: "auth-password", abstract: "Submit 2FA password")
        @Argument(help: "2FA password")
        var password: String
        func run() async throws { try await AuthHelper.sendPassword(password) }
    }
}

// MARK: - Commands

extension TelegramAll {
    struct Me: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Get your profile info")

        func run() async throws {
            try await TelegramAll.withClient { client in
                try await TelegramAll.waitForAuth(client)
                print(try await client.getMe())
            }
        }
    }

    struct Chats: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List recent conversations")

        @Option(name: .long, help: "Max chats to return (default 50)")
        var limit: Int = 50

        func run() async throws {
            try await TelegramAll.withClient { client in
                try await TelegramAll.waitForAuth(client)
                print(try await client.getChats(limit: limit))
            }
        }
    }

    struct History: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Read message history from a chat")

        @Argument(help: "Chat ID")
        var chatID: Int64

        @Option(name: .long, help: "Page size per TDLib fetch (default 50)")
        var limit: Int = 50

        @Option(name: .long, help: "Total cap for auto-pagination; omit for single page")
        var maxMessages: Int?

        @Option(name: .long, help: "Lower bound YYYY-MM-DD (inclusive)")
        var since: String?

        @Option(name: .long, help: "Upper bound YYYY-MM-DD (inclusive)")
        var until: String?

        @Option(name: .long, help: "If set, dump to this .md file instead of printing JSON")
        var dumpMarkdown: String?

        @Option(name: .long, help: "Label used for outgoing messages in markdown (default 我)")
        var selfLabel: String = "我"

        func run() async throws {
            // Before the credentials, the TDLib lock and the login (#157); the exporter checks again when it writes.
            if let path = dumpMarkdown { try validateOutputPath(path) }
            try await TelegramAll.withClient { client in
                try await TelegramAll.waitForAuth(client)

                let sinceDate = try parseCLIDate(since, flagName: "--since", endOfDay: false)
                let untilDate = try parseCLIDate(until, flagName: "--until", endOfDay: true)

                if let path = dumpMarkdown {
                    let exporter = MarkdownExporter(client: client)
                    let summary = try await exporter.dumpChatToMarkdown(
                        chatId: chatID,
                        outputPath: path,
                        maxMessages: maxMessages ?? 5000,
                        sinceDate: sinceDate,
                        untilDate: untilDate,
                        selfLabel: selfLabel
                    )
                    print(summary)
                    return
                }

                print(try await client.getChatHistory(
                    chatId: chatID,
                    limit: limit,
                    fromMessageId: 0,
                    maxMessages: maxMessages,
                    sinceDate: sinceDate,
                    untilDate: untilDate
                ))
            }
        }

        /// Wraps `TelegramAllLib.parseISODate` / `parseUntilDate` so CLI shares
        /// the same regex pre-check + DST-safe end-of-day logic as MCP (#8 A2).
        /// The `endOfDay` flag selects between since-bound (start-of-day) and
        /// until-bound (the day's last instant, inclusive) semantics — fixes prior CLI bug
        /// where `--until 2026-04-17` parsed to 00:00:00 and dropped the day's
        /// later messages.
        private func parseCLIDate(_ s: String?, flagName: String, endOfDay: Bool) throws -> Foundation.Date? {
            do {
                return try endOfDay ? parseUntilDate(s) : parseISODate(s)
            } catch let e as DateParseError {
                // Reuse old phrasing for CLI UX. Don't quote DateParseError's
                // own description verbatim — the resulting "--since Date format
                // invalid: ..." reads like the flag is named "--since Date".
                throw ValidationError("\(flagName) must be YYYY-MM-DD; got \(e.input)")
            }
        }
    }

    struct Search: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "Search messages in a chat")

        @Argument(help: "Chat ID")
        var chatID: Int64

        @Argument(help: "Search query")
        var query: String

        @Option(name: .long, help: "Max results (default 50)")
        var limit: Int = 50

        func run() async throws {
            try await TelegramAll.withClient { client in
                try await TelegramAll.waitForAuth(client)
                print(try await client.searchMessages(chatId: chatID, query: query, limit: limit))
            }
        }
    }

    struct Send: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "Send a text message, or files with --file (sent files cannot be recalled)")

        @Argument(help: "Chat ID")
        var chatID: Int64

        @Argument(help: "Message text; with --file, the caption on the first file")
        var text: String?

        @Option(name: .customLong("file"), help: "Absolute path of a file to send (repeatable, in order)")
        var files: [String] = []

        @Flag(help: "Send the files as photos, compressed by Telegram")
        var photo = false

        @Flag(name: .customLong("no-compress"), help: "With --photo: send the images as original files")
        var noCompress = false

        @Option(help: "Seconds to wait for the send results, 1 to 1800 (default 60 for a text message, 300 with --file)")
        var timeout: Int?

        /// The wait: `--timeout`, else 300 seconds for files and 60 for a text
        /// message (#130).
        var waitSeconds: Int { timeout ?? (files.isEmpty ? 60 : 300) }

        /// What to add when a text message is still unconfirmed as the
        /// command exits: nil otherwise.
        static func exitNotice(forAnswer answer: String) -> String? {
            guard let object = try? JSONSerialization.jsonObject(with: Data(answer.utf8)) as? [String: Any],
                  object["status"] as? String == "unconfirmed" else { return nil }
            return "telegram-all has exited before the send result arrived, so the message may not have been sent. "
                + "Check the chat before sending again."
        }

        /// Writes the notice, or loses it: the message was accepted, so an unwritable
        /// standard error must not end the command with a failure. `write(_:)` raises an
        /// Objective-C exception Swift cannot catch, and a pipe nobody reads sends SIGPIPE.
        /// That signal stays ignored until the command exits, for the buffered answer and
        /// the log lines still to be written. It is ignored in this process only: a flag on
        /// the descriptor would stay on a pipe that other commands of the shell line share.
        static func writeNotice(_ notice: String, to output: FileHandle = .standardError) {
            _ = signal(SIGPIPE, SIG_IGN)
            try? output.write(contentsOf: Data((notice + "\n").utf8))
        }

        var sendKind: SendKind { photo ? .photo(compress: !noCompress) : .document }

        func validate() throws {
            if files.isEmpty && text == nil {
                throw ValidationError("Give the message text, or one or more --file")
            }
            if noCompress && !photo {
                throw ValidationError("--no-compress needs --photo")
            }
            if let timeout, !(1...1800).contains(timeout) {
                throw ValidationError("--timeout must be between 1 and 1800")
            }
        }

        func run() async throws {
            try await TelegramAll.withClient { client in
                try await TelegramAll.waitForAuth(client)
                guard !files.isEmpty else {
                    let answer = try await client.sendMessage(chatId: chatID, text: text ?? "", timeout: .seconds(waitSeconds))
                    print(answer)
                    if let notice = Self.exitNotice(forAnswer: answer) {
                        Self.writeNotice(notice)
                    }
                    return
                }
                let checked = try SendFileCheck.check(files)
                let report = try await client.sendFiles(
                    chatId: chatID, files: checked, kind: sendKind, caption: text,
                    replyToMessageId: nil, timeout: .seconds(waitSeconds))
                print(report.json())
            }
        }
    }

    struct Contacts: AsyncParsableCommand {
        static let configuration = CommandConfiguration(abstract: "List your contacts")

        func run() async throws {
            try await TelegramAll.withClient { client in
                try await TelegramAll.waitForAuth(client)
                print(try await client.getContacts())
            }
        }
    }
}
