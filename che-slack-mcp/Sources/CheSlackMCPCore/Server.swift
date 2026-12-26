import Foundation
import CheMCPKit
import SlackWebLib

/// The che-slack-mcp server: one process for every imported workspace
/// (design: 一個 process 管多個 workspace). Nothing is read from the
/// Keychain at startup; each tool call reads what it needs, so a workspace
/// imported or removed while the server runs is seen on the next call.
public final class CheSlackMCPServer: Sendable {
    public static let name = "che-slack-mcp"
    /// The version reported as `serverInfo.version`. `slack-all` reports its
    /// own copy of the same number (Sources/slack-all/main.swift); bump both.
    public static let version = "0.10.0"

    /// The line `CheSlackMCP --version` prints. The release build runs the
    /// built binary with `--version` and expects exactly this line
    /// (PsychQuant/che-msg#114); change it only together with
    /// scripts/release/build-release.sh.
    public static var versionLine: String { "\(name) \(version)" }

    /// Whether argv asks for the version: its first argument is `--version`,
    /// as for che-telegram-all-mcp. `main.swift` answers before anything else,
    /// so the answer reads no Keychain item, no stdin and nothing from the
    /// network. Every other argv starts the server, as before.
    public static func asksForVersion(_ arguments: [String]) -> Bool {
        arguments.count > 1 && arguments[1] == "--version"
    }

    private let server: Server
    let handler: SlackToolHandler

    /// The production server: the Keychain through `security`, and Slack
    /// paced by `SLACK_MCP_MIN_INTERVAL_MS` and `SLACK_MCP_MAX_CONCURRENCY`.
    /// An override outside its range is ignored with a warning on standard
    /// error (stdout carries JSON-RPC).
    public convenience init() async throws {
        let client = SlackWebClient(pacing: SlackPacingConfig.fromEnvironment())
        await self.init(handler: SlackToolHandler(store: SlackCredentialStore(), client: client))
    }

    init(handler: SlackToolHandler) async {
        self.handler = handler
        server = Server(
            name: Self.name,
            version: Self.version,
            capabilities: .init(tools: .init())
        )
        await registerHandlers()
    }

    /// Serves standard input and output until the input ends, and then ends the process.
    public func run() async -> Never {
        await StdioServer.run(server)
    }

    private func registerHandlers() async {
        await server.setHandler(for: ListTools.self) { _, _ in
            .init(tools: SlackToolHandler.tools)
        }
        await server.setHandler(for: CallTool.self) { [handler] params, _ in
            await handler.callTool(name: params.name, arguments: params.arguments)
        }
    }
}
