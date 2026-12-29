import ArgumentParser
import Foundation
import TelegramAllLib

extension TelegramAll {
    struct Sync: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            abstract: "The resident process that keeps TDLib's local database up to date",
            subcommands: [SyncRun.self, SyncInstall.self, SyncUninstall.self, SyncStatus.self]
        )
    }

    struct SyncRun: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "run",
            abstract: "Hold TDLib and keep its database up to date until SIGTERM or Control-C",
            discussion: """
            While it runs, Claude Code sessions read the local database, and no other process opens TDLib. \
            It archives chats and downloads media for those sessions when they ask for it, and does nothing else for them. \
            telegram-all sync install lets launchd run it; started by hand, it ends with this terminal. \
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

    struct SyncInstall: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "install",
            abstract: "Let launchd run the sync process at every login, starting now",
            discussion: """
            Writes a launchd user agent that names this telegram-all, and loads it. It says what it does before it does it. \
            It refuses when the login is not complete, which it checks by opening TDLib for a moment, when the API \
            credentials are not in the Keychain, and when this telegram-all is in a build or temporary directory. \
            Run it again after you have replaced telegram-all.
            """
        )

        func run() async throws {
            try await SyncAgent.ofThisUser(say: { print($0) }).install(executable: SyncAgent.executableOfThisProcess) {
                print("Checking the login. Unless the sync process runs already, TDLib is opened for a moment; "
                    + "nothing is sent that logs in.")
                try await SyncLogin.checkThisAccount()
            }
        }
    }

    struct SyncUninstall: AsyncParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "uninstall",
            abstract: "End the installed sync process and remove its launchd agent",
            discussion: "TDLib's database and the login stay as they are."
        )

        func run() async throws { try await SyncAgent.ofThisUser(say: { print($0) }).uninstall() }
    }

    struct SyncStatus: ParsableCommand {
        static let configuration = CommandConfiguration(
            commandName: "status",
            abstract: "Whether the sync process is installed, how it is doing, and who holds TDLib"
        )

        func run() throws { SyncAgent.ofThisUser(say: { _ in }).currentStatus().forEach { print($0) } }
    }
}
