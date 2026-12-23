import XCTest
@testable import TelegramBotAPI

/// A value JSON cannot hold is an error the caller can catch (PsychQuant/che-msg#147).
/// `JSONSerialization.data(withJSONObject:)` raises an Objective-C exception for one, which
/// Swift's `catch` does not see: without the check, these tests end the test process.
final class TelegramJSONTests: XCTestCase {
    private func message(of call: () async throws -> [String: Any]) async -> String? {
        do {
            _ = try await call()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    private func refused(_ method: String) -> String {
        "The \(method) request was not sent: a parameter has a value JSON cannot hold "
            + "(a number that is not finite, or an unsupported type)"
    }

    // spectra-scenario: telegram-bot-api / Request parameter that JSON cannot hold / coordinates that are not finite, and a date as the chat id
    func testARequestParameterThatIsNotJSONIsRefused() async {
        let api = StubbedTelegram.makeAPI()
        let nan = await message { try await api.sendLocation(chatId: "1", latitude: .nan, longitude: 121) }
        XCTAssertEqual(nan, refused("sendLocation"))
        let infinite = await message { try await api.sendLocation(chatId: "1", latitude: 25, longitude: .infinity) }
        XCTAssertEqual(infinite, refused("sendLocation"))
        let date = await message { try await api.getChat(chatId: Date()) }
        XCTAssertEqual(date, refused("getChat"))
        XCTAssertEqual(StubbedTelegram.bodies.count, 0, "nothing was sent")
    }

    /// `isValidJSONObject` refuses text that is not valid Unicode as a value but lets it pass as a
    /// key, and then the writer throws an `NSError` of its own.
    func testAKeyThatIsNotValidUnicodeIsRefusedLikeAValue() async {
        let api = StubbedTelegram.makeAPI()
        let loneSurrogate = NSString(characters: [0xD800], length: 1)
        let value = await message { try await api.getChat(chatId: loneSurrogate) }
        XCTAssertEqual(value, refused("getChat"))
        let key = await message { try await api.getChat(chatId: [loneSurrogate: 1] as NSDictionary) }
        XCTAssertEqual(key, refused("getChat"))
        XCTAssertEqual(StubbedTelegram.bodies.count, 0, "nothing was sent")
    }

    // spectra-scenario: telegram-bot-api / Request parameter that JSON cannot hold / a call after a refused one
    func testTheNextCallAfterARefusedOneIsSent() async throws {
        let api = StubbedTelegram.makeAPI()
        let first = await message { try await api.sendLocation(chatId: "1", latitude: .nan, longitude: 121) }
        XCTAssertNotNil(first)
        let answer = try await api.sendLocation(chatId: "1", latitude: 25, longitude: 121.5)
        XCTAssertEqual((answer["result"] as? [String: Any])?["message_id"] as? Int, 7)
        XCTAssertEqual(StubbedTelegram.bodies.count, 1)
        XCTAssertEqual(StubbedTelegram.bodies.first as NSDictionary?,
                       ["chat_id": "1", "latitude": 25, "longitude": 121.5])
    }

    // spectra-scenario: telegram-bot-api / Answer that JSON cannot hold / an answer holding NaN
    func testAnAnswerThatIsNotJSONIsRefused() {
        XCTAssertThrowsError(try TelegramJSON.answerText(["ok": true, "result": ["latitude": Double.nan]])) { error in
            XCTAssertEqual(error.localizedDescription,
                           "Telegram carried out the call, but its answer has a value JSON cannot hold and cannot be shown. "
                               + "Repeating the call repeats its effect.")
        }
    }

    func testAnAnswerIsWrittenIndentedWithSortedKeys() throws {
        XCTAssertEqual(try TelegramJSON.answerText(["result": ["b": 1, "a": "文"], "ok": true]),
                       """
                       {
                         "ok" : true,
                         "result" : {
                           "a" : "文",
                           "b" : 1
                         }
                       }
                       """)
    }

    /// Nothing stops a new caller from using the unchecked writer except this: no file but
    /// `TelegramJSON.swift` calls it. The MCP server and the `telegram-bot` command cannot be made
    /// to receive an invalid answer in a test, so this is what holds them to the checked one.
    func testOnlyOneFileWritesJSON() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        let writers = try files.filter { file in
            try String(contentsOf: file, encoding: .utf8)
                .range(of: #"JSONSerialization\s*\.\s*(data|writeJSONObject)\s*\("#, options: .regularExpression) != nil
        }
        XCTAssertEqual(writers.map(\.lastPathComponent), ["TelegramJSON.swift"])
    }
}
