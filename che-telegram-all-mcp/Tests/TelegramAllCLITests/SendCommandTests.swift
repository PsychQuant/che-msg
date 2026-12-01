import XCTest
import TelegramAllLib
@testable import telegram_all

/// `telegram-all send` attaches files with `--file` (PsychQuant/che-msg#116):
/// the text becomes the caption, `--photo` sends photos, `--no-compress` only
/// with `--photo`, and without `--file` the text stays required.
final class SendCommandTests: XCTestCase {
    // spec-example: telegram-all-cli / send parses repeated file options
    func testSendParsesRepeatedFileOptions() throws {
        let documents = try TelegramAll.Send.parse(["42", "報告", "--file", "/tmp/a.pdf", "--file", "/tmp/b.pdf"])
        XCTAssertEqual(documents.chatID, 42)
        XCTAssertEqual(documents.text, "報告")
        XCTAssertEqual(documents.files, ["/tmp/a.pdf", "/tmp/b.pdf"])
        XCTAssertEqual(documents.sendKind, .document)

        let photos = try TelegramAll.Send.parse(["42", "--file", "/tmp/p.png", "--photo", "--no-compress"])
        XCTAssertEqual(photos.chatID, 42)
        XCTAssertNil(photos.text)
        XCTAssertEqual(photos.files, ["/tmp/p.png"])
        XCTAssertEqual(photos.sendKind, .photo(compress: false))

        let text = try TelegramAll.Send.parse(["42", "hello"])
        XCTAssertEqual(text.text, "hello")
        XCTAssertEqual(text.files, [])
    }

    // spec-example: telegram-all-cli / send without text or files is a usage error
    func testSendWithoutTextOrFilesIsAUsageError() {
        XCTAssertThrowsError(try TelegramAll.Send.parse(["42"]))
        XCTAssertThrowsError(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf", "--no-compress"]))
    }

    func testTimeoutIsBetween1And1800() throws {
        XCTAssertEqual(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf"]).timeout, 300)
        XCTAssertEqual(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf", "--timeout", "1800"]).timeout, 1800)
        for bad in ["0", "1801"] {
            XCTAssertThrowsError(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf", "--timeout", bad]), bad)
        }
    }
}
