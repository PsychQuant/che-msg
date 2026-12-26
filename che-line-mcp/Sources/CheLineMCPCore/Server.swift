import Foundation
import LineLocalReader
import LineChatKit
import CheMCPKit

public enum LineServer {
    public static let name = "che-line-mcp"
    public static let version = "0.6.0-dev"

    public static func check() throws -> Data {
        try lineJSON(LineService().localStatus())
    }

    /// Only the host can request a preflight. There is no path, key or
    /// account-selection MCP argument that can switch the authorized scope.
    private static func nativeService() -> LineService {
        let environment = ProcessInfo.processInfo.environment
        let scope: NativeScope?
        if let account = environment["CHE_LINE_TEST_ACCOUNT_ID"], !account.isEmpty,
           let chat = environment["CHE_LINE_TEST_CHAT_ID"], !chat.isEmpty {
            scope = NativeScope(account: account, chat: chat)
        } else {
            scope = nil
        }
        return nativeService(reader: NativeReader(), scope: scope)
    }

    static func nativeService(reader: NativeReader, scope: NativeScope?) -> LineService {
        do {
            return .native(.success(try reader.verify(scope)))
        } catch let failure as ReadFailure {
            return .native(.failure(failure))
        } catch {
            return .native(.failure(ReadFailure("unknown")))
        }
    }

    public static func verifyNative() throws -> (report: Data, ready: Bool) {
        let status = nativeService().localStatus()
        return (try lineJSON(status), status.canReadMessages)
    }

    /// Embedding API for a trusted host. The transaction must be open in
    /// this process and belong to the primary file in the native directory.
    /// The standalone CLI never accepts a transaction, key, or alternate path.
    public static func verifyNative(session: any AuthorizedSQLiteSession, accountID: String,
                                    chatID: String) throws -> (report: Data, ready: Bool) {
        let service = nativeService(reader: NativeReader(session: session),
                                    scope: NativeScope(account: accountID, chat: chatID))
        let status = service.localStatus()
        return (try lineJSON(status), status.canReadMessages)
    }

    /// Revalidate in this server process. No earlier preflight grants access.
    public static func run(session: any AuthorizedSQLiteSession, accountID: String, chatID: String) async -> Never {
        let service = nativeService(reader: NativeReader(session: session),
                                    scope: NativeScope(account: accountID, chat: chatID))
        await serve(service)
    }

    public static func run(native: Bool = false) async -> Never {
        await serve(native ? nativeService() : LineService())
    }

    /// The host selects a single .txt file or a dedicated directory once.
    public static func runExports(root: URL? = nil, allowDownload: Bool = false) async -> Never {
        if let root {
            await serve(LineService(exports: ExportReader(root: root)))
        }
        let download: LineService.Downloader?
        let chatList: LineService.ChatListSearch?
        if allowDownload {
            chatList = { query, limit in
                let work = Task.detached(priority: .userInitiated) { try ChatList.search(query: query, limit: limit) }
                return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            }
            download = { title in
                let work = Task.detached(priority: .userInitiated) { try LineDownload.run(chatTitle: title) }
                return try await withTaskCancellationHandler { try await work.value } onCancel: { work.cancel() }
            }
        } else {
            download = nil
            chatList = nil
        }
        await serve(LineService(library: LoadedLibrary(), download: download, chatList: chatList))
    }

    /// Queries never start a reader or interact with LINE.
    public static func runBackground(base: URL? = nil) async -> Never {
        await serve(LineService(background: BackgroundStore(base: base)))
    }

    /// Serves standard input and output until the input ends, and then ends the process.
    private static func serve(_ service: LineService) async -> Never {
        let server = Server(name: name, version: version, capabilities: .init(tools: .init()))
        await server.setHandler(for: ListTools.self) { _, _ in
            ListTools.Result(tools: service.tools)
        }
        await server.setHandler(for: CallTool.self) { params, _ in
            try await service.call(params.name, arguments: params.arguments ?? [:])
        }
        await StdioServer.run(server)
    }
}
