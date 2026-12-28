import XCTest
@testable import TelegramAllLib

/// An archive that is cancelled, as the sync process does before it gives TDLib up (PsychQuant/che-msg#62).
final class ArchiveCancellationTests: XCTestCase {
    /// Cancels the task that asks for a page or a file, and answers all the same.
    private struct Cancelling: ArchiveHistorySource, ArchiveMediaDownloading {
        let file: URL
        let cancelsAtPage: Bool
        var cancelsAtDownload = true
        private let photo: [String: Any] = ["id": NSNumber(value: 5), "date": NSNumber(value: 1_790_000_000), "type": "photo",
                                            "file": ["id": NSNumber(value: 1), "size": NSNumber(value: 3)]]

        func page(chatId: Int64, fromMessageId: Int64, limit: Int) async throws -> [[String: Any]] {
            if cancelsAtPage { withUnsafeCurrentTask { $0?.cancel() } }
            return fromMessageId == 0 ? [photo] : []
        }
        func download(fileId: Int) async throws -> String {
            if cancelsAtDownload { withUnsafeCurrentTask { $0?.cancel() } }
            return file.path
        }
        func message(chatId: Int64, messageId: Int64) async throws -> [String: Any] { photo }
    }

    // spectra-scenario: telegram-chat-archive / An archive that is cancelled / cancelled before a day file and before a media file
    func testACancelledArchiveWritesNoFurtherFile() async throws {
        for cancelsAtPage in [true, false] {
            let output = try SyncFixture.directory(for: self)
            let downloaded = output.appendingPathComponent("downloaded.jpg")
            try Data("jpg".utf8).write(to: downloaded)
            let source = Cancelling(file: downloaded, cancelsAtPage: cancelsAtPage)
            let archiver = ChatArchiver(source: source, sourceKind: .tdlib, isSynced: { true }, media: source)
            let outcome = await Task { _ = try await archiver.archive(.init(chatId: 777, outputDir: output, utcOffset: "+08:00")) }.result
            XCTAssertThrowsError(try outcome.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
            let chat = output.appendingPathComponent("777")
            let days = try FileManager.default.contentsOfDirectory(atPath: chat.path).filter { $0.hasSuffix(".md") }
            XCTAssertEqual(days.count, cancelsAtPage ? 0 : 1, "what was written before stays")
            XCTAssertFalse(ArchiveMedia.holdsFile(ArchiveMedia.directory(chatDir: chat, messageId: 5)))
        }
    }

    // spectra-scenario: telegram-chat-archive / An archive that is cancelled / cancelled while a file is prepared
    func testAFilePreparedWhenTheArchiveIsCancelledIsNotPublished() async throws {
        let output = try SyncFixture.directory(for: self)
        let downloaded = output.appendingPathComponent("downloaded.jpg")
        try Data("jpg".utf8).write(to: downloaded)
        let source = Cancelling(file: downloaded, cancelsAtPage: true, cancelsAtDownload: false)
        let photo = try await source.message(chatId: 777, messageId: 5)
        let hasFailed = await Task {
            await ArchiveMedia.ensure(photo, chatDir: output, downloader: source, maxBytes: nil,
                                      markQuarantined: { _ in withUnsafeCurrentTask { $0?.cancel() } }) == .failed
        }.value
        XCTAssertTrue(hasFailed)
        let media = ArchiveMedia.directory(chatDir: output, messageId: 5)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: media.path), [], "the temporary file is gone too")

        let days = output.appendingPathComponent("days"), day = "2026-10-11"
        func write(_ id: Int64, cancelled: Bool) async -> Result<Void, Error> {
            await Task {
                if cancelled { withUnsafeCurrentTask { $0?.cancel() } }
                _ = try ArchiveDayFile.write(directory: days, chatId: 1, day: day, utcOffset: "+08:00",
                                             messages: [.init(id: id, date: Date(timeIntervalSince1970: 1_791_680_400), sender: "Alex", body: "a")])
            }.result
        }
        let new = await write(1, cancelled: true)
        XCTAssertThrowsError(try new.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: days.path), [])
        try await write(1, cancelled: false).get()
        let file = days.appendingPathComponent("\(day).md"), before = try Data(contentsOf: file)
        let replaced = await write(2, cancelled: true)
        XCTAssertThrowsError(try replaced.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
        XCTAssertEqual(try Data(contentsOf: file), before)
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: days.path), ["\(day).md"])
    }
}
