import XCTest
@preconcurrency import TDLibKit
@testable import TelegramAllLib

/// TDLibKit errors on the archive path (PsychQuant/che-msg#69). The end-to-end run showed
/// them reaching the server as "TDLibKit.Error error 1", and a rate limit in that form
/// (`429 "Too Many Requests: retry after N"`) was not recognised by the archiver.
final class ArchiveTDLibErrorTests: XCTestCase {
    func testFloodWaitFromTDLibKitIsRecognised() async {
        do {
            _ = try await tdlibCall { () async throws -> Int in throw TDLibKit.Error(code: 429, message: "Too Many Requests: retry after 30") }
            XCTFail("expected an error")
        } catch {
            XCTAssertEqual(ChatArchiver.floodWaitSeconds(error), 30)
            guard case TelegramAllLib.TDLibClient.TDError.tdlibError(code: let code, message: let message) = error else {
                return XCTFail("not mapped: \(error)")
            }
            XCTAssertEqual(code, 429)
            XCTAssertEqual(message, "Too Many Requests: retry after 30")
        }
    }

    func testOtherTDLibKitErrorsKeepTheirMessageExcept406() async {
        for (code, message, expected) in [(400, "Chat not found", "Chat not found"), (406, "internal", "")] {
            do {
                _ = try await tdlibCall { () async throws -> Int in throw TDLibKit.Error(code: code, message: message) }
                XCTFail("expected an error")
            } catch TelegramAllLib.TDLibClient.TDError.tdlibError(code: let gotCode, message: let gotMessage) {
                XCTAssertEqual(gotCode, code)
                XCTAssertEqual(gotMessage, expected)
            } catch {
                XCTFail("not mapped: \(error)")
            }
        }
    }

    /// The conversion both kinds of request use: `tdlibCall`, and `mapTDLibError` for the four
    /// authentication requests. `TDLibRequestTests` checks in the sources which request uses which.
    // spectra-scenario: telegram-auth-error-reporting / no request bypasses the conversion / conversion per request kind
    func testConversionPerRequestKind() async {
        let rows: [(request: String, code: Int, message: String, expected: String)] = [
            ("getUser", 400, "User not found", "User not found"),
            ("getChatHistory page", 429, "Too Many Requests: retry after 30", "Too Many Requests: retry after 30"),
            ("sendMessage", 406, "internal", ""),
        ]
        for row in rows {
            do {
                _ = try await tdlibCall { () async throws -> Int in throw TDLibKit.Error(code: row.code, message: row.message) }
                XCTFail("\(row.request): expected an error")
            } catch TelegramAllLib.TDLibClient.TDError.tdlibError(code: let code, message: let message) {
                XCTAssertEqual(code, row.code, row.request)
                XCTAssertEqual(message, row.expected, row.request)
            } catch {
                XCTFail("\(row.request): not mapped: \(error)")
            }
        }
        XCTAssertNoThrow(try mapTDLibError(TDLibKit.Error(code: 406, message: "internal")), "setAuthenticationPhoneNumber")
    }

    func testOtherErrorsPassThrough() async {
        do {
            _ = try await tdlibCall { () async throws -> Int in throw CocoaError(.fileNoSuchFile) }
            XCTFail("expected an error")
        } catch let error as CocoaError {
            XCTAssertEqual(error.code, .fileNoSuchFile)
        } catch {
            XCTFail("changed: \(error)")
        }
    }

    /// A chat TDLib has not seen yet is created from its id (the end-to-end run got
    /// "Chat not found" for Saved Messages in a freshly opened TDLib), by every tool since #71.
    /// An id no chat can be created from has no kind.
    func testChatIdRanges() {
        XCTAssertEqual(TDLibChatID(123_456_789), .user(123_456_789))
        XCTAssertEqual(TDLibChatID(1_099_511_627_775), .user(1_099_511_627_775))
        XCTAssertEqual(TDLibChatID(1_099_511_627_776), nil)
        XCTAssertEqual(TDLibChatID(-123_456_789), .basicGroup(123_456_789))
        XCTAssertEqual(TDLibChatID(-999_999_999_999), .basicGroup(999_999_999_999))
        XCTAssertEqual(TDLibChatID(-1_000_000_000_000), nil)
        XCTAssertEqual(TDLibChatID(-1_001_234_567_890), .supergroup(1_234_567_890))
        XCTAssertEqual(TDLibChatID(-1_997_852_516_352), .supergroup(997_852_516_352))
        XCTAssertEqual(TDLibChatID(-1_997_852_516_353), nil)   // secret chats start here
        XCTAssertEqual(TDLibChatID(-2_000_000_000_001), nil)
        XCTAssertEqual(TDLibChatID(0), nil)
    }

    /// Negating Int64.min traps; the classifier must not (it would kill the MCP server).
    func testMostNegativeIdDoesNotTrap() {
        XCTAssertEqual(TDLibChatID(Int64.min), nil)
        XCTAssertEqual(TDLibChatID(Int64.max), nil)
    }

    /// Both archive sources page strictly below the cursor, whatever the underlying call returns.
    func testCursorFilter() {
        let page: [[String: Any]] = [["id": NSNumber(value: 30)], ["id": NSNumber(value: 20)], ["id": NSNumber(value: 10)]]
        XCTAssertEqual(ArchiveCursor.strictlyBelow(page, cursor: 20).compactMap { ($0["id"] as? NSNumber)?.int64Value }, [10])
        XCTAssertEqual(ArchiveCursor.strictlyBelow(page, cursor: 0).count, 3)
    }
}
