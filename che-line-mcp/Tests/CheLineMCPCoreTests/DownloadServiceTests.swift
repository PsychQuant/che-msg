import Foundation
import LineChatKit
import LineLocalReader
import CheMCPKit
import Testing
@testable import CheLineMCPCore

struct DownloadServiceTests {
    private actor Delayed {
        var calls = 0
        var pending: CheckedContinuation<Void, Never>?

        func action() async -> LoadedSummary {
            calls += 1
            if calls == 1 { await withCheckedContinuation { pending = $0 } }
            return LoadedSummary(status: "updated", matched: 5, added: 2, messages: 7, skipped: 1)
        }

        func finish() {
            pending?.resume()
            pending = nil
        }
    }

    // spectra-scenario: line-ax-export / Forbid custom download targets
    @Test func rejectArgumentsBeforeInvokingAnything() async throws {
        let reader = ExportReader(root: URL(fileURLWithPath: "/never-open-this-file"))
        let service = LineService(exports: reader, download: { _ in
            Issue.record("unwanted download")
            throw ReadFailure("unreachable")
        })
        let tools = await service.tools
        #expect(tools.count == 6)
        for key in ["path", "output_path", "chat_id", "key", "click", "confirm", "testPanel"] {
            let output = try await service.call("download_chat_history", arguments: [key: "SENSITIVE"])
            #expect(output.isError == true)
            #expect(output.structuredContent?.objectValue?["reason"] == "invalid_arguments")
            #expect(!String(describing: output).contains("SENSITIVE"))
        }
    }

    // spectra-scenario: line-ax-export / Discover the download action
    @Test func rejectReentryAndReturnOnlyCounts() async throws {
        let mock = Delayed()
        let reader = ExportReader(root: URL(fileURLWithPath: "/unused"))
        let service = LineService(exports: reader, download: { _ in await mock.action() })
        let tools = await service.tools
        #expect(tools.filter { $0.annotations.readOnlyHint == true }.count == 5)
        #expect(await mock.calls == 0)
        let task = Task { try await service.call("download_chat_history", arguments: [:]) }
        let deadline = ContinuousClock.now + .seconds(2)
        while await mock.pending == nil, ContinuousClock.now < deadline { await Task.yield() }
        try #require(await mock.pending != nil)
        let second = try await service.call("download_chat_history", arguments: [:])
        await mock.finish()
        #expect(second.structuredContent?.objectValue?["reason"] == "capture_busy")
        #expect(await mock.calls == 1)
        let saved = try await task.value
        #expect(saved.isError == false)
        #expect(saved.structuredContent?.objectValue == [
            "status": "updated", "message_count": 7, "skipped_count": 1,
            "access_path": "background-file", "source": "line-background", "partial": true,
            "coverage": "loaded_rows", "complete_history": false, "partial_reasons": ["loaded_messages_only", "unparsed_rows"],
            "matched_count": 5, "added_count": 2])
    }

    @Test func downloadsNeverRequireAnExistingChatAndErrorsAreRedacted() async throws {
        let reader = ExportReader(root: URL(fileURLWithPath: "/unused"))
        for reason in ["accessibility_required", "line_activated", "/Users/DO-NOT-LOG"] {
            let service = LineService(exports: reader, download: { _ in throw ReadFailure(reason) })
            let result = try await service.call("download_chat_history", arguments: [:])
            #expect(result.isError == true)
            #expect(result.structuredContent?.objectValue?["reason"] == .string(reason.hasPrefix("/") ? "unknown" : reason))
            #expect(!String(describing: result).contains("DO-NOT-LOG"))
            if reason == "accessibility_required" {
                #expect(result.structuredContent?.objectValue?["message"]?.stringValue?.contains("--setup") == true)
            }
        }
    }

    // spectra-scenario: line-ax-export / The pressed row belongs to another name / What the caller is told
    @Test(arguments: [("chat_ambiguous", "改名"), ("other_chat_opened", "已讀")])
    func refusedTargetSaysWhatToDo(reason: String, hint: String) async throws {
        let service = LineService(exports: ExportReader(root: URL(fileURLWithPath: "/unused")),
                                  download: { _ in throw ReadFailure(reason) })
        let result = try await service.call("download_chat_history", arguments: ["chat_title": "讀書會"])
        let answer = try #require(result.structuredContent?.objectValue)
        #expect(result.isError == true && answer["type"] == "target_unavailable" && answer["reason"] == .string(reason))
        #expect(answer["message"]?.stringValue?.contains(hint) == true)
    }

    private func ambiguityMessage(_ code: String) async throws -> String {
        let service = LineService(exports: ExportReader(root: URL(fileURLWithPath: "/unused")),
                                  download: { _ in throw ReadFailure(code) })
        let result = try await service.call("download_chat_history", arguments: ["chat_title": "讀書會"])
        let answer = try #require(result.structuredContent?.objectValue)
        #expect(result.isError == true && answer["type"] == "target_unavailable" && answer["reason"] == "chat_ambiguous")
        #expect(!String(describing: result).contains("讀書會"))
        return try #require(answer["message"]?.stringValue)
    }

    // spectra-scenario: line-ax-export / A name is not unique / Which chat to rename
    @Test func theRequestedNameIsNotUnique() async throws {
        let message = try await ambiguityMessage("chat_ambiguous")
        #expect(message.contains("要下載的聊天室名稱不是唯一的") && message.contains("把其中一個改名"))
        #expect(!message.contains("目前開著"))
    }

    // spectra-scenario: line-ax-export / A name is not unique / Which chat to rename
    @Test func theNameOfTheOpenChatIsNotUnique() async throws {
        let message = try await ambiguityMessage("open_chat_ambiguous")
        #expect(message.contains("目前開著的聊天室名稱不是唯一的") && message.contains("把目前開著的聊天室改名"))
        #expect(!message.contains("要下載"))
    }

    // spectra-scenario: line-ax-export / A name is not unique / Which chat to rename
    @Test func oneRowFitsBothNames() async throws {
        let message = try await ambiguityMessage("chat_shares_open_row")
        #expect(message.contains("要下載的名稱一字不差") && message.contains("把目前開著的聊天室改名"))
    }

    @Test func targetIsExactAndNotReflectedToTheCaller() async throws {
        let service = LineService(exports: ExportReader(root: URL(fileURLWithPath: "/unused")), download: { title in
            #expect(title == "讀書會")
            throw ReadFailure("chat_ambiguous")
        })
        let valid = try await service.call("download_chat_history", arguments: ["chat_title": "讀書會"])
        #expect(valid.structuredContent?.objectValue?["reason"] == "chat_ambiguous")
        #expect(!String(describing: valid).contains("讀書會"))
        let invalid: [Value] = [" ", "讀書會\n", "讀書會 ", "讀\n書會", false, 123, .string(String(repeating: "a", count: 257))]
        for title in invalid {
            let bad = try await service.call("download_chat_history", arguments: ["chat_title": title])
            #expect(bad.structuredContent?.objectValue?["reason"] == "invalid_arguments")
        }
    }

    @Test func capturedHistoryIsQueryableAndGapsNeverOpenAnExportDialog() async throws {
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LoadedLibrary(root: root)
        let service = LineService(library: library, download: { name in
            guard name == "課程討論" else { throw ReadFailure("history_gap") }
            return try library.update(read: {
                LoadedTranscript([
                    BackgroundRow("合成訊息第一筆", minute: 475),
                    BackgroundRow("合成訊息第二筆", minute: 476),
                    BackgroundRow("合成訊息第三筆", minute: 477)
                ], title: name)
            })
        })
        let first = try await service.call("download_chat_history", arguments: ["chat_title": "課程討論"])
        #expect(first.structuredContent?.objectValue?["added_count"] == 3)
        #expect(!String(describing: first).contains("合成訊息"))
        let second = try await service.call("download_chat_history", arguments: ["chat_title": "課程討論"])
        #expect(second.structuredContent?.objectValue?["status"] == "current")
        #expect(second.structuredContent?.objectValue?["added_count"] == 0)
        let gap = try await service.call("download_chat_history", arguments: [:])
        #expect(gap.isError == true && gap.structuredContent?.objectValue?["reason"] == "history_gap")
        let readOnly = LineService(library: library)
        let available = await readOnly.tools
        #expect(available.count == 5)
        let result = try await readOnly.call("search_chats", arguments: ["query": "課程"])
        let chat = try #require(result.structuredContent?.objectValue?["items"]?.arrayValue?.first?.objectValue)
        let key = try #require(chat["chat_id"])
        let response = try await service.call("get_chat_history", arguments: ["chat_id": key])
        let data = try #require(response.structuredContent?.objectValue)
        #expect(data["partial"] == true && data["source"] == "line-background")
        #expect(data["items"]?.arrayValue?.count == 3)
        #expect(data["items"]?.arrayValue?.first?.objectValue?["text"] == "合成訊息第三筆")
    }

    @Test func readOnlyModesCannotInvokeCaptures() async throws {
        let reader = ExportReader(root: URL(fileURLWithPath: "/never-read"))
        for service in [LineService(), LineService(exports: reader),
                        LineService(background: BackgroundStore(base: reader.root))] {
            await #expect(throws: MCPError.self) {
                try await service.call("download_chat_history", arguments: [:])
            }
        }
    }
}
