import CheMCPKit
import XCTest
@testable import CheTelegramBotMCPCore

/// `send_location` takes any JSON number (PsychQuant/che-msg#148). The arguments go through
/// `JSONDecoder`, as an MCP request's do: the SDK turns `25` and `25.0` into `Value.int`.
final class SendLocationToolTests: XCTestCase {
    private func sendLocation(_ json: String) async throws -> (text: String, isError: Bool?) {
        let server = await CheTelegramBotMCPServer(api: StubbedTelegram.makeAPI())
        let arguments = try JSONDecoder().decode([String: Value].self, from: Data(json.utf8))
        let result = await server.handleToolCall(name: "send_location", arguments: arguments)
        guard case .text(let text, _, _) = try XCTUnwrap(result.content.first) else {
            XCTFail("expected a text block")
            return ("", result.isError)
        }
        return (text, result.isError)
    }

    // spectra-scenario: telegram-bot-mcp-tools / Coordinates given as numbers / whole and fractional coordinates
    func testWholeAndFractionalCoordinatesAreSent() async throws {
        let cases: [(json: String, latitude: Double, longitude: Double)] = [
            (#"{"chat_id": "1", "latitude": 25, "longitude": 121.5}"#, 25, 121.5),
            (#"{"chat_id": "1", "latitude": 25.0, "longitude": 121.0}"#, 25, 121),
            (#"{"chat_id": "1", "latitude": 0, "longitude": -70}"#, 0, -70),
            (#"{"chat_id": "1", "latitude": 25.5, "longitude": 121.25}"#, 25.5, 121.25),
        ]
        for c in cases {
            let answer = try await sendLocation(c.json)
            XCTAssertEqual(answer.isError, false, "\(c.json): \(answer.text)")
            XCTAssertTrue(answer.text.contains(#""message_id" : 7"#), answer.text)
            XCTAssertEqual(StubbedTelegram.methods, ["sendLocation"], c.json)
            XCTAssertEqual(StubbedTelegram.bodies.first as NSDictionary?,
                           ["chat_id": "1", "latitude": c.latitude, "longitude": c.longitude], c.json)
        }
    }

    // spectra-scenario: telegram-bot-mcp-tools / Coordinate missing or not a number / missing, string, boolean and null coordinates
    func testACoordinateThatIsNotANumberIsRefused() async throws {
        for json in [#"{"chat_id": "1", "latitude": 25}"#,
                     #"{"chat_id": "1", "latitude": "25", "longitude": 121}"#,
                     #"{"chat_id": "1", "latitude": "nan", "longitude": 121}"#,
                     #"{"chat_id": "1", "latitude": true, "longitude": 121}"#,
                     #"{"chat_id": "1", "latitude": null, "longitude": 121}"#] {
            let answer = try await sendLocation(json)
            XCTAssertEqual(answer.isError, true, json)
            XCTAssertEqual(answer.text, "Error: latitude and longitude are required", json)
            XCTAssertEqual(StubbedTelegram.methods, [], json)
        }
    }
}
