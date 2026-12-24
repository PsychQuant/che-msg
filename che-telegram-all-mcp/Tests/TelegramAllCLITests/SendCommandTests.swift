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
        XCTAssertEqual(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf", "--timeout", "1800"]).waitSeconds, 1800)
        XCTAssertThrowsError(try TelegramAll.Send.parse(["42", "hello", "--timeout", "0"]))
        for bad in ["0", "1801"] {
            XCTAssertThrowsError(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf", "--timeout", bad]), bad)
        }
    }

    // spec-example: telegram-all-cli / send resolves the default timeout
    func testSendResolvesTheDefaultTimeout() throws {
        XCTAssertEqual(try TelegramAll.Send.parse(["42", "hello"]).waitSeconds, 60)
        XCTAssertEqual(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf"]).waitSeconds, 300)
        XCTAssertEqual(try TelegramAll.Send.parse(["42", "hello", "--timeout", "5"]).waitSeconds, 5)
        XCTAssertEqual(try TelegramAll.Send.parse(["42", "--file", "/tmp/a.pdf", "--timeout", "900"]).waitSeconds, 900)
    }

    /// The CLI closes TDLib right after answering, so an unconfirmed text
    /// message is reported with what that means (#130).
    func testAnUnconfirmedTextMessageGetsTheExitNotice() throws {
        let notice = try XCTUnwrap(TelegramAll.Send.exitNotice(forAnswer: #"{"id":101,"status":"unconfirmed"}"#))
        for phrase in ["exited", "may not have been sent", "check the chat"] {
            XCTAssertTrue(notice.lowercased().contains(phrase), phrase)
        }
        XCTAssertNil(TelegramAll.Send.exitNotice(forAnswer: #"{"id":5001,"status":"sent"}"#))
        XCTAssertNil(TelegramAll.Send.exitNotice(forAnswer: "not json"))
    }

    /// The message was accepted, so losing the notice must not end the command with an
    /// exception or a signal: a caller would take that for a failed send and send again.
    // spectra-scenario: telegram-all-cli / The notice of an unconfirmed message cannot be written / send keeps its exit status when standard error cannot be written
    func testSendKeepsItsExitStatusWhenStandardErrorCannotBeWritten() throws {
        let open = Pipe()
        TelegramAll.Send.writeNotice("notice", to: open.fileHandleForWriting)
        try open.fileHandleForWriting.close()
        XCTAssertEqual(try open.fileHandleForReading.readToEnd(), Data("notice\n".utf8))

        TelegramAll.Send.writeNotice("notice", to: try XCTUnwrap(FileHandle(forReadingAtPath: "/dev/null")))

        let before = signal(SIGPIPE, SIG_DFL)
        defer { _ = signal(SIGPIPE, before) }
        let abandoned = Pipe()
        try abandoned.fileHandleForReading.close()
        TelegramAll.Send.writeNotice("notice", to: abandoned.fileHandleForWriting)
        // What the command still writes before it exits must not end it either.
        XCTAssertEqual(write(abandoned.fileHandleForWriting.fileDescriptor, "x", 1), -1)
        XCTAssertEqual(errno, EPIPE)
        // The pipe can be shared with other processes, so it is left as it was.
        XCTAssertEqual(fcntl(abandoned.fileHandleForWriting.fileDescriptor, F_GETNOSIGPIPE), 0)
    }
}
