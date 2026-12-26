import XCTest
import CheMCPKit
@testable import CheTelegramAllMCPCore
import TelegramAllLib

/// `since_date` / `until_date`: #10 range sanity, #4 date parsing, and the dump's date arguments.
/// Split out of ServerHandlerLogicTests.swift (#26).
final class ParseDateInArgsTests: XCTestCase {

    // MARK: - #10 C2: since_date / until_date range sanity check

    /// `since > until` previously silently filtered to empty result with no
    /// error. New: throws "since_date must be earlier than until_date".
    func testSinceAfterUntilThrows() {
        XCTAssertThrowsError(try parseGetChatHistoryArgs([
            "chat_id": .int(100),
            "since_date": .string("2026-12-31"),
            "until_date": .string("2026-01-01"),
        ])) { error in
            XCTAssertEqual((error as? HandlerArgError)?.description,
                           "since_date must be earlier than until_date")
        }
    }

    /// Boundary: same date → since at 00:00 < until at 23:59:59, should pass.
    func testSinceEqualsUntilSameDayAccepted() throws {
        let parsed = try parseGetChatHistoryArgs([
            "chat_id": .int(100),
            "since_date": .string("2026-04-17"),
            "until_date": .string("2026-04-17"),
        ])
        XCTAssertNotNil(parsed.sinceDate)
        XCTAssertNotNil(parsed.untilDate)
    }

    /// Only since: range check skipped (no upper bound to compare).
    func testOnlySinceAccepted() throws {
        let parsed = try parseGetChatHistoryArgs([
            "chat_id": .int(100),
            "since_date": .string("2026-04-17"),
        ])
        XCTAssertNotNil(parsed.sinceDate)
        XCTAssertNil(parsed.untilDate)
    }

    /// Only until: range check skipped.
    func testOnlyUntilAccepted() throws {
        let parsed = try parseGetChatHistoryArgs([
            "chat_id": .int(100),
            "until_date": .string("2026-04-17"),
        ])
        XCTAssertNil(parsed.sinceDate)
        XCTAssertNotNil(parsed.untilDate)
    }

    /// Dump parser parity for #10 C2.
    func testDumpSinceAfterUntilThrows() {
        XCTAssertThrowsError(try parseDumpChatToMarkdownArgs([
            "chat_id": .int(100),
            "output_path": .string("/tmp/x.md"),
            "since_date": .string("2026-12-31"),
            "until_date": .string("2026-01-01"),
        ])) { error in
            XCTAssertEqual((error as? HandlerArgError)?.description,
                           "since_date must be earlier than until_date")
        }
    }

    // MARK: - #4: date parsing

    /// Literal epochs, as in `testUntilDateUsesEndOfDay`; `Calendar.current` as
    /// the oracle fails under a Japanese-calendar Region (#121).
    func testSinceDateValidParsed() throws {
        for (zone, start) in [("Asia/Taipei", 1_776_355_200.0), ("UTC", 1_776_384_000.0)] {
            let parsed = try parseGetChatHistoryArgs(["chat_id": .int(100), "since_date": .string("2026-04-17")],
                                                     timeZone: XCTUnwrap(TimeZone(identifier: zone)))
            XCTAssertEqual(parsed.sinceDate?.timeIntervalSince1970, start, zone)
        }
        // Without a zone, the server's.
        let parsed = try parseGetChatHistoryArgs(["chat_id": .int(100), "since_date": .string("2026-04-17")])
        XCTAssertEqual(try XCTUnwrap(parsed.sinceDate), try parseISODate("2026-04-17", timeZone: .current))
    }

    func testUntilDateUsesEndOfDay() throws {
        // Literal epochs in two zones: whatever the host's zone, at least one
        // differs from it, so a handler that ignores the zone it is given, or
        // pins UTC, fails here (#16, #19).
        for (zone, end) in [("Asia/Taipei", 1_776_441_599.0), ("UTC", 1_776_470_399.0)] {
            let parsed = try parseGetChatHistoryArgs(["chat_id": .int(100), "until_date": .string("2026-04-17")],
                                                     timeZone: XCTUnwrap(TimeZone(identifier: zone)))
            XCTAssertEqual(parsed.untilDate?.timeIntervalSince1970, end, zone)
        }
        // Without a zone, the server's.
        let parsed = try parseGetChatHistoryArgs(["chat_id": .int(100), "until_date": .string("2026-04-17")])
        XCTAssertEqual(parsed.untilDate, try parseUntilDate("2026-04-17", timeZone: .current))
    }

    func testInvalidDateFormatThrows() {
        // #11: error message text is part of the MCP contract
        XCTAssertThrowsError(try parseGetChatHistoryArgs([
            "chat_id": .int(100),
            "since_date": .string("2026/04/17"),
        ])) { error in
            XCTAssertEqual(
                (error as? DateParseError)?.description,
                "Date format invalid: expected YYYY-MM-DD, got \"2026/04/17\""
            )
        }
        XCTAssertThrowsError(try parseGetChatHistoryArgs([
            "chat_id": .int(100),
            "until_date": .string("not-a-date"),
        ])) { error in
            XCTAssertEqual(
                (error as? DateParseError)?.description,
                "Date format invalid: expected YYYY-MM-DD, got \"not-a-date\""
            )
        }
    }

    func testDumpInvalidDateThrows() {
        XCTAssertThrowsError(try parseDumpChatToMarkdownArgs([
            "chat_id": .int(100),
            "output_path": .string("/tmp/x.md"),
            "since_date": .string("2026/04/17"),
        ]))
    }

    /// Parity with get_chat_history: the dump uses the same until_date parser.
    func testDumpUntilDateUsesEndOfDay() throws {
        for (zone, end) in [("Asia/Taipei", 1_776_441_599.0), ("UTC", 1_776_470_399.0)] {
            let parsed = try parseDumpChatToMarkdownArgs(
                ["chat_id": .int(100), "output_path": .string("/tmp/x.md"), "until_date": .string("2026-04-17")],
                timeZone: XCTUnwrap(TimeZone(identifier: zone)))
            XCTAssertEqual(parsed.untilDate?.timeIntervalSince1970, end, zone)
        }
        let parsed = try parseDumpChatToMarkdownArgs(
            ["chat_id": .int(100), "output_path": .string("/tmp/x.md"), "until_date": .string("2026-04-17")])
        XCTAssertEqual(parsed.untilDate, try parseUntilDate("2026-04-17", timeZone: .current))
    }

    /// #28 through the real path: a DST day as both since_date and until_date
    /// passes validateDateRange and keeps its whole wall-clock day.
    func testADSTDayPassesTheDateRangeCheck() throws {
        let cases: [(zone: String, day: String, start: TimeInterval, end: TimeInterval)] = [
            ("America/New_York", "2026-11-01", 1_793_505_600, 1_793_595_599),
            ("Australia/Sydney", "2026-10-04", 1_791_036_000, 1_791_118_799),
        ]
        for c in cases {
            let zone = try XCTUnwrap(TimeZone(identifier: c.zone))
            let args: [String: Value] = ["chat_id": .int(100), "since_date": .string(c.day), "until_date": .string(c.day)]
            let history = try parseGetChatHistoryArgs(args, timeZone: zone)
            XCTAssertEqual(history.sinceDate?.timeIntervalSince1970, c.start, c.zone)
            XCTAssertEqual(history.untilDate?.timeIntervalSince1970, c.end, c.zone)
            var dumpArgs = args; dumpArgs["output_path"] = .string("/tmp/x.md")
            XCTAssertNoThrow(try parseDumpChatToMarkdownArgs(dumpArgs, timeZone: zone), c.zone)
        }
    }
}
