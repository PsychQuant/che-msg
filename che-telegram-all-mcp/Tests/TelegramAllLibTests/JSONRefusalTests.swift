import XCTest
@testable import TelegramAllLib

/// Values JSON cannot hold are errors, not the end of the process and not an empty answer
/// (PsychQuant/che-msg#102). `JSONSerialization` raises an Objective-C exception for them.
final class JSONRefusalTests: XCTestCase {
    private func text(of write: () throws -> String) -> String {
        do { return try write() } catch { return error.localizedDescription }
    }

    // spectra-scenario: telegram-all-lib / Answer that JSON cannot hold / values JSON cannot hold
    func testValuesJSONCannotHoldAreRefused() {
        let refused = "The answer has a value JSON cannot hold (a number that is not finite, or an unsupported type) and cannot be shown."
        let answers: [(Any, String)] = [
            ([["latitude": Double.nan]], refused),
            (["latitude": Double.infinity], refused),
            (["date": Date()], refused),
            ([["id": 5, "text": "嗨", "media": NSNull()] as [String: Any]], #"[{"id":5,"media":null,"text":"嗨"}]"#),
        ]
        for (answer, expected) in answers {
            XCTAssertEqual(text { try JSONOutput.string(answer) }, expected, "\(answer)")
            XCTAssertEqual(text { try LocalTDLibReader.json(answer) }, expected, "local cache: \(answer)")
        }
    }

    // spectra-scenario: telegram-all-lib / Answer of a call that changed something / a sent message whose answer holds NaN
    func testCallsThatChangedSomethingSaySo() throws {
        XCTAssertEqual(text { try JSONOutput.string(["latitude": Double.nan], afterChange: true) },
                       "TDLib carried out the call, but its answer has a value JSON cannot hold and cannot be shown. "
                           + "Repeating the call repeats its effect.")

        // Without TDLib, which methods say it can only be read in the source.
        let client = try source("TelegramAllLib/TDLibClient.swift")
        let methods = client.components(separatedBy: "\n    public func ").dropFirst()
        let saying = methods.filter { $0.contains("afterChange: true") }.map { $0.prefix { $0 != "(" } }
        XCTAssertEqual(saying, ["sendMessage", "editMessage", "forwardMessages", "createGroup"])
        XCTAssertTrue(client.contains("        try JSONOutput.string(value, afterChange: afterChange)\n"), "toJSON passes it on")
        XCTAssertFalse(client.contains("try? toJSON("), "a refused answer is an error, not another answer")
    }

    func testNoOtherFileWritesJSONDirectly() throws {
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertGreaterThan(files.count, 20)
        let writers = try files.filter {
            try String(contentsOf: $0, encoding: .utf8).contains("JSONSerialization.data(")
        }.map(\.lastPathComponent)
        XCTAssertEqual(writers, ["JSONOutput.swift"])
    }

    // spectra-scenario: telegram-history-export / History that is not a list of messages / an object instead of a list
    func testADumpStopsWhenTheHistoryIsNotAList() async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("json-refusal-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }

        for (history, isWritten) in [("{}", false), ("[]", true)] {
            let file = directory.appendingPathComponent("\(isWritten).md")
            let result: String
            do {
                result = try await MarkdownExporter(client: Source(history: history))
                    .dumpChatToMarkdown(chatId: 42, outputPath: file.path)
            } catch {
                result = error.localizedDescription
            }
            if isWritten {
                XCTAssertTrue(result.contains(#""message_count":0"#), result)
            } else {
                XCTAssertEqual(result, "The chat history could not be read as a list of messages; nothing was written.")
            }
            XCTAssertEqual(FileManager.default.fileExists(atPath: file.path), isWritten, history)
        }
    }

    private struct Source: MarkdownExportSource {
        let history: String
        func getChat(chatId: Int64) async throws -> String { #"{"id":42,"title":"t","type":"private"}"# }
        func getChatHistory(chatId: Int64, limit: Int, fromMessageId: Int64, maxMessages: Int?,
                            sinceDate: Date?, untilDate: Date?) async throws -> String { history }
        func getUser(userId: Int64) async throws -> String { "{}" }
    }

    private var sources: URL {
        URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().appendingPathComponent("Sources")
    }

    private func source(_ path: String) throws -> String {
        try String(contentsOf: sources.appendingPathComponent(path), encoding: .utf8)
    }
}
