import XCTest
@testable import TelegramAllLib

/// An archive that is cancelled, as the sync process does before it gives TDLib up (PsychQuant/che-msg#62).
final class ArchiveCancellationTests: XCTestCase {
    /// Cancels the task that asks for a page or a file, and answers all the same.
    private struct Cancelling: ArchiveHistorySource, ArchiveMediaDownloading {
        let file: URL
        let cancelsAtPage: Bool
        private let photo: [String: Any] = ["id": NSNumber(value: 5), "date": NSNumber(value: 1_790_000_000), "type": "photo",
                                            "file": ["id": NSNumber(value: 1), "size": NSNumber(value: 3)]]

        func page(chatId: Int64, fromMessageId: Int64, limit: Int) async throws -> [[String: Any]] {
            if cancelsAtPage { withUnsafeCurrentTask { $0?.cancel() } }
            return fromMessageId == 0 ? [photo] : []
        }
        func download(fileId: Int) async throws -> String {
            withUnsafeCurrentTask { $0?.cancel() }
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
            let outcome = await Task { try await archiver.archive(.init(chatId: 777, outputDir: output, utcOffset: "+08:00")) }.result
            XCTAssertThrowsError(try outcome.get()) { XCTAssertTrue($0 is CancellationError, "\($0)") }
            let chat = output.appendingPathComponent("777")
            let days = try FileManager.default.contentsOfDirectory(atPath: chat.path).filter { $0.hasSuffix(".md") }
            XCTAssertEqual(days.count, cancelsAtPage ? 0 : 1, "what was written before stays")
            XCTAssertFalse(ArchiveMedia.holdsFile(ArchiveMedia.directory(chatDir: chat, messageId: 5)))
        }
    }
}
