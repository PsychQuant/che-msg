import Foundation
import LineChatKit
import LineLocalReader
import CheMCPKit
import Testing
@testable import CheLineMCPCore

struct ChatListServiceTests {
    private static let reader = ExportReader(root: URL(fileURLWithPath: "/never-open-this-file"))

    private func service(_ search: @escaping LineService.ChatListSearch) -> LineService {
        LineService(exports: Self.reader, download: { title in
            guard title == "小晴🌻" else { throw ReadFailure("chat_window_not_found") }
            return LoadedSummary(status: "current", matched: 3, added: 0, messages: 3, skipped: 0)
        }, chatList: search)
    }

    // spectra-scenario: line-ax-export / Offer the search only where a download is possible / A caller that has only part of the name
    @Test func aPartOfTheNameGivesATitleTheDownloadAccepts() async throws {
        let service = service { query, limit in
            #expect(query == "小晴" && limit == 20)
            return ChatList.search([["小晴🌻, 明天見的內文, 昨天"]], query: query, limit: limit)
        }
        let result = try await service.call("search_chat_list", arguments: ["query": "小晴"])
        let answer = try #require(result.structuredContent?.objectValue)
        #expect(result.isError == false && answer["status"] == "found" && answer["source"] == "line-chat-list")
        #expect(answer["items"] == [["title": "小晴🌻", "unique": true, "whole_name": true]])
        #expect(answer["row_count"] == 1 && answer["unreadable_row_count"] == 0 && answer["match_count"] == 1)
        #expect(!String(describing: result).contains("內文"))
        let title = try #require(answer["items"]?.arrayValue?.first?.objectValue?["title"])
        let saved = try await service.call("download_chat_history", arguments: ["chat_title": title])
        #expect(saved.isError == false)
        let missed = try await service.call("download_chat_history", arguments: ["chat_title": "小晴"])
        #expect(missed.structuredContent?.objectValue?["message"]?.stringValue?.contains("search_chat_list") == true)
    }

    // spectra-scenario: line-ax-export / Offer the search only where a download is possible
    @Test func onlyTheDownloadModeListsIt() async throws {
        let tools = await service { _, _ in throw ReadFailure("unreachable") }.tools
        #expect(tools.count == 7)
        let tool = try #require(tools.first { $0.name == "search_chat_list" })
        #expect(tool.annotations.readOnlyHint == true && tool.annotations.idempotentHint == true)
        for other in [LineService(), LineService(exports: Self.reader),
                      LineService(background: BackgroundStore(base: Self.reader.root))] {
            #expect(await !other.tools.contains { $0.name == "search_chat_list" })
            await #expect(throws: MCPError.self) { try await other.call("search_chat_list", arguments: ["query": "小晴"]) }
        }
    }

    @Test func badArgumentsNeverReachLine() async throws {
        let service = service { _, _ in
            Issue.record("unwanted read")
            throw ReadFailure("unreachable")
        }
        let bad: [[String: Value]] = [[:], ["query": " "], ["query": 1], ["query": "小晴", "limit": 0], ["query": "小晴", "chat_id": "a"]]
        for arguments in bad {
            let result = try await service.call("search_chat_list", arguments: arguments)
            #expect(result.isError == true && result.structuredContent?.objectValue?["reason"] == "invalid_arguments")
        }
    }

    @Test(arguments: [("chat_list_unavailable", "聊天清單"), ("accessibility_required", "--setup")])
    func failuresSayWhatToDo(reason: String, hint: String) async throws {
        let result = try await service { _, _ in throw ReadFailure(reason) }.call("search_chat_list", arguments: ["query": "小晴"])
        #expect(result.isError == true && result.structuredContent?.objectValue?["reason"] == .string(reason))
        #expect(result.structuredContent?.objectValue?["message"]?.stringValue?.contains(hint) == true)
    }
}
