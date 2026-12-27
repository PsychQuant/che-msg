import XCTest
@testable import TelegramAllLib

/// The two requests the sync process takes and its answers, as lines of JSON (PsychQuant/che-msg#62). Synthetic
/// chats; the directories are made in a private place.
final class SyncRequestTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = URL(fileURLWithPath: try SyncFixture.directory(for: self).path).standardizedFileURL
    }

    private func decode(_ json: String) throws -> SyncRequest {
        try SyncRequest(line: Data(json.utf8))
    }

    func testARequestArrivesAsItWasSent() throws {
        let archive = ChatArchiver.Request(chatId: -1_001_234_567_890, outputDir: root, afterMessageId: 9000,
                                           since: Date(timeIntervalSince1970: 1_767_196_800), utcOffset: "+08:00",
                                           maxMediaBytes: 10_000_000, retryMediaMessageIds: [7100, 7300],
                                           prefersRecordedOffset: true)
        let least = ChatArchiver.Request(chatId: 777, outputDir: root, utcOffset: "-03:30")
        let requests: [SyncRequest] = [.archive(archive), .archive(least), .media(chatId: 777, messageId: 5, outputDir: root)]
        for request in requests {
            let line = try request.line()
            XCTAssertEqual(line.filter { $0 == UInt8(ascii: "\n") }.count, 1, "one line")
            XCTAssertEqual(line.last, UInt8(ascii: "\n"))
            XCTAssertEqual(try SyncRequest(line: line), request)
        }
    }

    func testWhatIsNotOneOfTheTwoRequestsIsRefused() throws {
        for (json, words) in [
            (#"{"kind":"send_message","chat_id":777,"text":"x"}"#, "kind"),
            (#"{"chat_id":777}"#, "cannot be read"),
            (#"{"kind":"archive","output_dir":"\#(root.path)","utc_offset":"+08:00","prefers_recorded_offset":false}"#, "cannot be read"),
            (#"{"kind":"media","chat_id":777,"message_id":"5","output_dir":"\#(root.path)"}"#, "cannot be read"),
            ("not JSON", "cannot be read"), ("", "cannot be read"), ("[]", "cannot be read"),
        ] {
            XCTAssertThrowsError(try decode(json), json) {
                let refusal = $0 as? SyncRequest.Refusal
                XCTAssertTrue(refusal?.reason.contains(words) == true, "\(json): \($0)")
                XCTAssertFalse(refusal?.reason.contains("send_message") == true, "what was sent is not repeated")
            }
        }
    }

    /// The sync process does not rely on the server's check: it answers with the same message.
    // spectra-scenario: telegram-sync-process / Parameters checked again / parameters the sync process refuses itself
    func testTheRulesForTheParametersAreCheckedAgain() throws {
        let claude = root.appendingPathComponent("project/.claude/rules")
        let linked = root.appendingPathComponent("chats")
        try FileManager.default.createDirectory(at: claude, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: linked, withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(at: linked.appendingPathComponent("777"), withDestinationURL: claude)
        func archive(_ dir: String, _ more: String = "", offset: String = "+08:00") -> String {
            #"{"kind":"archive","chat_id":777,"output_dir":"\#(dir)","utc_offset":"\#(offset)","prefers_recorded_offset":false\#(more)}"#
        }
        func media(_ dir: String, id: Int = 5) -> String {
            #"{"kind":"media","chat_id":777,"message_id":\#(id),"output_dir":"\#(dir)"}"#
        }
        let rows = [
            (archive("out"), "output_dir must be an absolute path"),
            (media(claude.path), ".claude directory"),
            (archive(linked.path), ".claude directory"),
            (archive(root.path, #","after_message_id":-1"#), "after_message_id"),
            (archive(root.path, offset: "+8"), "utc_offset"),
            (archive(root.path, #","max_media_bytes":-1"#), "max_media_bytes"),
            (archive(root.path, #","retry_media_message_ids":[7100,0]"#), "retry_media_message_ids"),
            (media(root.path, id: 0), "message_id"),
        ]
        for (json, words) in rows {
            XCTAssertThrowsError(try decode(json), json) {
                XCTAssertTrue(($0 as? ArchiveParameterError)?.message.contains(words) == true, "\(json): \($0)")
            }
        }
        XCTAssertNoThrow(try decode(archive(root.path)))
        XCTAssertNoThrow(try decode(media(root.path)))
    }

    func testAnAnswerArrivesAsItWasSent() throws {
        let answers: [SyncAnswer] = [
            .result("{\"source\":\"tdlib\"}\nsecond line"), .failure("downloading the media of message 5 failed"),
            .tdlibError(code: 400, message: "Chat not found", hint: "Call get_chats"),
            .tdlibError(code: 429, message: "Too Many Requests: retry after 9", hint: nil), .refused("the sync process is ending"),
        ]
        for answer in answers {
            let line = try answer.line()
            XCTAssertEqual(line.firstIndex(of: UInt8(ascii: "\n")), line.count - 1, "one line")
            XCTAssertEqual(try SyncAnswer(line: line), answer)
        }
        XCTAssertThrowsError(try SyncAnswer(line: Data("{}".utf8)))
    }

    /// The errors of the tools keep what the server needs to show them as its own.
    func testTheAnswerForAnError() {
        XCTAssertEqual(SyncAnswer(error: TDLibClient.TDError.tdlibError(code: 429, message: "Too Many Requests")),
                       .tdlibError(code: 429, message: "Too Many Requests", hint: nil))
        let unknown = TDLibClient.TDError.unknownChat(chatId: 777, code: 400, message: "Chat not found")
        XCTAssertEqual(SyncAnswer(error: unknown), .tdlibError(code: 400, message: "Chat not found", hint: unknown.hint))
        XCTAssertEqual(SyncAnswer(error: ArchiveMedia.DownloadError.failed(messageId: 5)),
                       .failure("downloading the media of message 5 failed"))
        XCTAssertEqual(SyncAnswer(error: ArchiveParameterError(message: "output_dir is wrong")), .failure("output_dir is wrong"))
    }
}
