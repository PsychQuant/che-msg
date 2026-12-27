import XCTest
@testable import TelegramAllLib

/// The offset an archive call without `utc_offset` uses (PsychQuant/che-msg#150; telegram-chat-archive,
/// "Archive tool parameters"). The server is at +02:00 in summer and at +01:00 from 2026-10-25 on.
/// 1792497600 is 2026-10-20 14:00 at +02:00; 1793658600 is 2026-11-03 00:30 at +02:00 and
/// 2026-11-02 23:30 at +01:00. Synthetic messages only.
final class ArchiveOffsetTests: XCTestCase {
    private nonisolated(unsafe) static let october = message(100, at: 1_792_497_600)
    private nonisolated(unsafe) static let november = message(200, at: 1_793_658_600)

    private static func message(_ id: Int64, at unix: Int) -> [String: Any] {
        ["id": NSNumber(value: id), "chat_id": NSNumber(value: 777), "date": NSNumber(value: unix),
         "sender": ["type": "user", "user_id": NSNumber(value: 1001)], "is_outgoing": false,
         "type": "text", "text": "m\(id)"]
    }

    private func outputDir() -> URL {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("archive-offset-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return dir
    }

    /// One call: with `given`, or without `utc_offset` while the server is at `server`.
    private func archive(_ source: ChatArchiverTests.FakeSource, into dir: URL, given: String? = nil,
                         server: String, since: Date? = nil) async throws -> ChatArchiver.Result {
        let archiver = ChatArchiver(source: source, sourceKind: .tdlib, isSynced: { true })
        return try await archiver.archive(.init(chatId: 777, outputDir: dir, since: since, utcOffset: given ?? server,
                                                prefersRecordedOffset: given == nil))
    }

    /// Writes `777/<day>.md` with `offset` in its frontmatter (no `utc_offset` line for nil).
    private func preset(_ day: String, offset: String?, in dir: URL) throws {
        let chatDir = dir.appendingPathComponent("777")
        try FileManager.default.createDirectory(at: chatDir, withIntermediateDirectories: true)
        let line = offset.map { "utc_offset: \"\($0)\"\n" } ?? ""
        try Data("---\nchat_id: 777\ndate: \(day)\n\(line)---\n\n".utf8)
            .write(to: chatDir.appendingPathComponent("\(day).md"))
    }

    private func text(_ day: String, in dir: URL) throws -> String {
        try String(contentsOf: dir.appendingPathComponent("777/\(day).md"), encoding: .utf8)
    }

    // spectra-scenario: telegram-chat-archive / The clock changes after the first archive / archived in summer, called again in winter
    func testAnArchiveStartedInSummerContinuesInWinter() async throws {
        let dir = outputDir()
        _ = try await archive(.init([Self.october]), into: dir, server: "+02:00")
        let october = try text("2026-10-20", in: dir)

        let second = try await archive(.init([Self.november, Self.october]), into: dir, server: "+01:00")

        XCTAssertEqual(second.files, ["777/2026-11-03.md"])
        let november = try text("2026-11-03", in: dir)
        XCTAssertTrue(november.contains("utc_offset: \"+02:00\"\n"), november)
        XCTAssertTrue(november.contains("**00:30 User 1001**：\nm200\n"), november)
        XCTAssertEqual(try text("2026-10-20", in: dir), october, "the day file already there is not rewritten")
    }

    // spectra-scenario: telegram-chat-archive / The clock changes after the first archive / which offset a call uses
    func testWhichOffsetACallUses() async throws {
        let rows: [(given: String?, recorded: String?, used: String?)] = [
            (nil, "+08:00", "+08:00"), (nil, nil, "+01:00"), ("+08:00", "+08:00", "+08:00"),
            ("+05:30", nil, "+05:30"), ("+01:00", "+08:00", nil),
        ]
        for (given, recorded, used) in rows {
            let row = "given \(given ?? "-"), recorded \(recorded ?? "-")"
            let dir = outputDir()
            if let recorded { try preset("2026-10-20", offset: recorded, in: dir) }
            let source = ChatArchiverTests.FakeSource([Self.november])
            do {
                let result = try await archive(source, into: dir, given: given, server: "+01:00")
                let expected = try XCTUnwrap(used, "\(row) should be refused")
                let file = try XCTUnwrap(result.files.first, row)
                let written = try String(contentsOf: dir.appendingPathComponent(file), encoding: .utf8)
                XCTAssertTrue(written.contains("utc_offset: \"\(expected)\"\n"), "\(row): \(written)")
            } catch let error as ArchiveDayFile.WriteError {
                XCTAssertNil(used, "\(row): \(error)")
                XCTAssertEqual(error, .offsetMismatch(existing: "+08:00", requested: "+01:00"), row)
                XCTAssertEqual(source.calls, 0, "refused before reading any page")
            }
        }
    }

    /// `since` is midnight of 2026-11-03 at the server's +01:00 (1793660400); at the recorded +02:00 that
    /// day starts at 1793656800, so the message of 00:30 on 2026-11-03 belongs to it.
    // spectra-scenario: telegram-chat-archive / The clock changes after the first archive / since_date starts at the recorded offset
    func testSinceDateStartsAtMidnightOfTheRecordedOffset() async throws {
        let dir = outputDir()
        try preset("2026-10-20", offset: "+02:00", in: dir)
        let before = Self.message(150, at: 1_793_656_799)   // 23:59:59 on 2026-11-02 at +02:00

        let result = try await archive(.init([Self.november, before]), into: dir, server: "+01:00",
                                       since: Date(timeIntervalSince1970: 1_793_660_400))

        XCTAssertEqual(result.files, ["777/2026-11-03.md"])
        XCTAssertEqual(result.newMessages, 1)
        XCTAssertTrue(result.complete)
    }

    // spectra-scenario: telegram-chat-archive / Day files whose offset cannot be used / day files refused without utc_offset
    func testDayFilesWithoutOneReadableOffsetAreRefused() async throws {
        let rows: [(files: [(String, String?)], naming: [String])] = [
            ([("2026-10-20", nil)], ["2026-10-20.md", "no readable utc_offset"]),
            ([("2026-10-20", "+02:00"), ("2026-10-21", nil)], ["2026-10-21.md", "no readable utc_offset"]),
            ([("2026-10-20", "+02:00"), ("2026-10-30", "+01:00")],
             ["utc_offset", "2026-10-20.md", "+02:00", "2026-10-30.md", "+01:00"]),
        ]
        for (files, naming) in rows {
            let dir = outputDir()
            for (day, offset) in files { try preset(day, offset: offset, in: dir) }
            let source = ChatArchiverTests.FakeSource([Self.november])
            do {
                _ = try await archive(source, into: dir, server: "+01:00")
                XCTFail("expected a refusal naming \(naming)")
            } catch let error as ArchiveDayFile.WriteError {
                for word in naming {
                    XCTAssertTrue(error.localizedDescription.contains(word), "\(word): \(error.localizedDescription)")
                }
            }
            XCTAssertEqual(source.calls, 0, "refused before reading any page")
            XCTAssertFalse(FileManager.default.fileExists(atPath: dir.appendingPathComponent("777/2026-11-03.md").path))
        }
    }

    /// `-00:00` and `+00:00` are one offset; the first file's spelling is kept.
    func testZeroWrittenTwoWaysIsOneOffset() async throws {
        let dir = outputDir()
        try preset("2026-10-20", offset: "-00:00", in: dir)
        try preset("2026-10-21", offset: "+00:00", in: dir)
        let result = try await archive(.init([Self.november]), into: dir, server: "+01:00")
        XCTAssertEqual(result.files, ["777/2026-11-02.md"])
    }

    /// The offset is read only from a regular file: a FIFO would block the call, a link would be read
    /// outside the archive (#76).
    func testAFirstDayFileThatIsALinkOrAFIFOIsRefusedUnread() async throws {
        for link in [true, false] {
            let dir = outputDir()
            try preset("2026-10-21", offset: "+02:00", in: dir)
            let file = dir.appendingPathComponent("777/2026-10-20.md")
            if link {
                try FileManager.default.createSymbolicLink(at: file, withDestinationURL: dir.appendingPathComponent("777/2026-10-21.md"))
            } else {
                XCTAssertEqual(mkfifo(file.path, 0o600), 0)
            }
            do {
                _ = try await archive(.init([Self.november]), into: dir, server: "+01:00")
                XCTFail("expected a refusal")
            } catch let error as ArchiveDayFile.WriteError {
                XCTAssertEqual(error, .notRegularFile(day: "2026-10-20"))
            }
        }
    }
}
