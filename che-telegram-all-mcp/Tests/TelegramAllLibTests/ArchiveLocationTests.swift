import XCTest
@testable import TelegramAllLib

/// An archive inside a git work tree is written, with a warning (PsychQuant/che-msg#151;
/// telegram-chat-archive, "Archive tool parameters" and "Single message media download tool").
/// The refusal of `.claude` directories is pinned at the tools, in `ArchiveToolTests`.
final class ArchiveLocationTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("location-\(UUID().uuidString)")
        try make("project/notes")
        addTeardownBlock { [root] in try? FileManager.default.removeItem(at: root!) }
    }

    private func make(_ relative: String) throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent(relative), withIntermediateDirectories: true)
    }

    private func link(_ relative: String, to target: String) throws {
        try FileManager.default.createSymbolicLink(at: root.appendingPathComponent(relative),
                                                   withDestinationURL: root.appendingPathComponent(target))
    }

    private func archive(to relative: String, _ source: ChatArchiverTests.FakeSource? = nil,
                         kind: ChatArchiver.Source = .tdlib) async throws -> [String: Any] {
        let source = source ?? .init([ChatArchiverTests.msg(30, 2)])
        let result = try await ChatArchiver(source: source, sourceKind: kind, isSynced: { true })
            .archive(.init(chatId: 777, outputDir: root.appendingPathComponent(relative), utcOffset: "+08:00"))
        return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(result.manifestJSON().utf8)) as? [String: Any])
    }

    /// The path in the warning is the resolved one (`/private/var` on macOS), so only its end is compared.
    private func assertNames(_ tree: String, _ warning: Any?, _ message: String = "", line: UInt = #line) {
        let text = warning as? String ?? "none"
        XCTAssertTrue(text.contains("\(root.lastPathComponent)/\(tree); "), "\(message): \(text)", line: line)
        XCTAssertTrue(text.contains("git ignores"), text, line: line)
    }

    // spectra-scenario: telegram-chat-archive / Output directory inside a git work tree / which archives get a warning
    func testWhichArchivesGetAWarning() async throws {
        for (git, output) in [("directory", "project/notes/a"), ("file", "project/notes/b"), ("directory", "link/c"),
                              ("none", "project/notes/d")] {
            let marker = root.appendingPathComponent("project/.git")
            try? FileManager.default.removeItem(at: marker)
            if git == "directory" { try make("project/.git") }
            if git == "file" { try Data("gitdir: elsewhere\n".utf8).write(to: marker) }
            if output.hasPrefix("link") { try link("link", to: "project/notes") }

            let manifest = try await archive(to: output)

            XCTAssertEqual(manifest["files"] as? [String], ["777/2026-10-11.md"], "written as usual: \(git) \(output)")
            if git == "none" {
                XCTAssertNil(manifest["warning"])
            } else {
                assertNames("project", manifest["warning"], "\(git) \(output)")
            }
        }
    }

    /// `<chat_id>/` may be a link, which the archive follows: where it leads is what counts.
    func testALinkedChatDirectoryIsFollowed() async throws {
        try make("project/.git")
        try make("out")
        try link("out/777", to: "project/notes")
        assertNames("project", try await archive(to: "out")["warning"])
    }

    /// The nearest repository is named, also one made below `output_dir`.
    func testTheNearestRepositoryIsNamed() async throws {
        try make("project/.git")
        try make("project/notes/777/.git")
        assertNames("project/notes/777", try await archive(to: "project/notes")["warning"])
    }

    func testAnEarlyStopAndACacheRunHaveTheWarningToo() async throws {
        try make("project/.git")
        let limited = ChatArchiverTests.FakeSource([])
        limited.failures = [TDLibClient.TDError.tdlibError(code: 429, message: "Too Many Requests: retry after 3600")]
        let stopped = try await archive(to: "project/notes", limited)
        XCTAssertEqual(stopped["stopped_reason"] as? String, "flood_wait")
        assertNames("project", stopped["warning"])
        assertNames("project", try await archive(to: "project/notes", kind: .localCache)["warning"])
    }

    // spectra-scenario: telegram-chat-archive / Media saved inside a git work tree / a photo saved in a project
    func testADownloadedFileInAGitWorkTreeHasAWarning() async throws {
        let downloader = ArchiveMediaTests.FakeDownloader(cache: root.appendingPathComponent("cache"))
        downloader.messages = [5: ArchiveMediaTests.media(5, 0, fileId: 12)]
        func download() async throws -> [String: Any] {
            let json = try await ArchiveMedia.downloadOne(chatId: 777, messageId: 5,
                                                               outputDir: root.appendingPathComponent("project/notes"),
                                                               downloader: downloader)
            return try XCTUnwrap(JSONSerialization.jsonObject(with: Data(json.utf8)) as? [String: Any])
        }
        let outside = try await download()
        XCTAssertNil(outside["warning"])
        try make("project/.git")
        let inside = try await download()   // the file is there already: the warning does not depend on a download
        assertNames("project", inside["warning"])
        XCTAssertEqual((inside["path"] as? String)?.hasSuffix("project/notes/777/media/5/photo.jpg"), true)
    }
}
