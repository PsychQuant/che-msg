import Foundation
import LineLocalReader
import Testing
@testable import LineChatKit

/// All chats here are synthetic. `OpenChat` can only be read, so a test needs
/// no list of the actions a download performed.
struct LoadedDownloadTests {
    private final class Fake: OpenChat {
        var title: String?
        var active = false
        init(_ title: String?) { self.title = title }
        func check() throws {
            if active { throw ReadFailure("line_activated") }
        }
        func selected() throws -> String? {
            try check()
            return title
        }
    }

    private func withLibrary(_ body: (LoadedLibrary) throws -> Void) throws {
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        try body(LoadedLibrary(root: root))
    }

    private func transcript(_ title: String?) -> LoadedTranscript {
        LoadedTranscript([BackgroundRow("合成的第一筆訊息", minute: 500), BackgroundRow("合成的第二筆訊息", minute: 501),
                          BackgroundRow("合成的第三筆訊息", minute: 502)], title: title)
    }

    /// As `LineDownload.run` does it, with windows that are only names.
    private func download(_ title: String?, open: [String?], to library: LoadedLibrary,
                          read: (Fake) throws -> Void = { _ in }) throws -> LoadedSummary {
        let ui = Fake(try ChatWindow.select(open, title: title, titleOf: { $0 }))
        return try LineDownload.capture(title, from: ui, library: library) {
            try read(ui)
            return transcript(ui.title)
        }
    }

    // spectra-scenario: line-ax-export / Choose a window in the background / Two open windows
    // spectra-scenario: line-ax-export / Background save
    @Test(arguments: [("讀書會", ["讀書會二", "讀書會"]), ("小明", ["小明"]), (nil, ["小明"])] as [(String?, [String?])])
    func anOpenChatIsCaptured(title: String?, open: [String?]) throws {
        try withLibrary { library in
            var reads = 0
            let result = try download(title, open: open, to: library) { _ in reads += 1 }
            #expect(result.status == "created" && result.added == 3 && reads == 1)
            #expect(try library.snapshot().chats.map(\.title) == [title ?? "小明"])
        }
    }

    // spectra-scenario: line-ax-export / A chat that is not open / Nothing is read or saved
    @Test func aChatThatIsNotOpenIsNeitherReadNorSaved() throws {
        try withLibrary { library in
            #expect(throws: ReadFailure("chat_window_not_found")) {
                try download("讀書會", open: ["小明"], to: library) { _ in Issue.record("read another chat") }
            }
            #expect(throws: ReadFailure("export_missing")) { try library.snapshot() }
        }
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / A change during the capture
    @Test(arguments: [("another chat", "view_changed"), ("foreground", "line_activated"), ("gap", "history_gap")])
    func anInterruptedCaptureSavesNothing(event: String, reason: String) throws {
        for title in ["小明", nil] {
            try withLibrary { library in
                #expect(throws: ReadFailure(reason)) {
                    try download(title, open: ["小明"], to: library) { ui in
                        switch event {
                        case "another chat": ui.title = "讀書會"
                        case "foreground": ui.active = true
                        default: throw ReadFailure("history_gap")
                        }
                    }
                }
                #expect(throws: ReadFailure("export_missing")) { try library.snapshot() }
            }
        }
    }

    @Test func aWindowThatShowsAnotherChatByNowIsNotRead() throws {
        try withLibrary { library in
            #expect(throws: ReadFailure("view_changed")) {
                try LineDownload.capture("讀書會", from: Fake("小明"), library: library) {
                    Issue.record("read another chat")
                    return transcript("讀書會")
                }
            }
        }
    }
}
