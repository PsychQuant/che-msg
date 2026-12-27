import ArgumentParser
import Foundation
import TelegramAllLib

extension TelegramAll {
    struct Sync: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "The resident process that keeps TDLib's local database up to date",
            subcommands: [SyncRun.self]
        )
    }

    struct SyncRun: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "run",
            abstract: "Hold TDLib and keep its database up to date until SIGTERM or Control-C",
            discussion: """
            While it runs, Claude Code sessions read the local database, and no other process opens TDLib. \
            It archives chats and downloads media for those sessions when they ask for it, and does nothing else for them. \
            It never logs in: log in first, with telegram-all auth-phone or with auth_run in a session. \
            The API credentials come from TELEGRAM_API_ID and TELEGRAM_API_HASH, or from the Keychain items of the same names.
            """
        )

        func run() async throws {
            try await Self.untilTerminated { .resident(log: { fputs($0 + "\n", stderr) }) }
        }

        /// Runs the process until SIGTERM or SIGINT. Fails when TDLib has not closed by then.
        static func untilTerminated<Client: SyncClient>(_ process: @escaping @Sendable () -> SyncProcess<Client>) async throws {
            guard await TerminationSignals.cancelling({ await process().run() }) else { throw ExitCode.failure }
        }
    }
}
