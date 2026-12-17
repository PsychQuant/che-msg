import XCTest
import TDLibKit
@testable import TelegramAllLib

/// A request whose answer TDLibKit's typed decode cannot read is sent raw
/// (PsychQuant/che-msg#130, `forwardMessages`): TDLib's `error` answer still
/// becomes the same error as through `tdlibCall`, a 406 without its message.
final class RawAnswerTests: XCTestCase {
    private func call(_ json: String) async throws -> Data {
        try await tdlibCall { try TDLibKit.TDLibClient.checkedRawAnswer(Data(json.utf8)) }
    }

    func testAnErrorAnswerBecomesTDLibsError() async {
        do {
            _ = try await call(#"{"@type":"error","code":400,"message":"MESSAGE_ID_INVALID","@extra":"x"}"#)
            XCTFail("expected an error")
        } catch TelegramAllLib.TDLibClient.TDError.tdlibError(let code, let message) {
            XCTAssertEqual(code, 400)
            XCTAssertEqual(message, "MESSAGE_ID_INVALID")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testA406AnswerLosesItsMessage() async {
        do {
            _ = try await call(#"{"@type":"error","code":406,"message":"SECRET_REASON"}"#)
            XCTFail("expected an error")
        } catch TelegramAllLib.TDLibClient.TDError.tdlibError(let code, let message) {
            XCTAssertEqual(code, 406)
            XCTAssertEqual(message, "")
        } catch {
            XCTFail("unexpected \(error)")
        }
    }

    func testAnyOtherAnswerIsReturnedAsItIs() async throws {
        let json = #"{"@type":"messages","total_count":1,"messages":[null]}"#
        let data = try await call(json)
        XCTAssertEqual(String(decoding: data, as: UTF8.self), json)
    }
}
