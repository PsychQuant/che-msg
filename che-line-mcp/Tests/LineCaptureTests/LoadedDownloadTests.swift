import Foundation
import LineLocalReader
import Testing
@testable import LineChatKit

/// All chats here are synthetic. `OpenChat` can only be read, so a test needs
/// no list of the actions a download performed.
struct LoadedDownloadTests {
    private final class Fake: OpenChat {
        var all: [String?]
        let own: Int
        var active = false
        private(set) var calls = 0
        /// Runs before the answer to each call, with its number.
        var onCall: (Int, Fake) -> Void = { _, _ in }
        init(_ all: [String?], own: Int = 0) { (self.all, self.own) = (all, own) }
        func headers() throws -> (all: [String?], own: Int) {
            calls += 1
            onCall(calls, self)
            if active { throw ReadFailure("line_activated") }
            return (all, own)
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
    private func download(_ title: String?, open: [String?], to library: LoadedLibrary, read: (Fake) throws -> Void = { _ in },
                          onCall: @escaping (Int, Fake) -> Void = { _, _ in }) throws -> LoadedSummary {
        let ui = Fake(open, own: try ChatWindow.select(Array(open.indices), title: title, headerOf: { open[$0] }))
        ui.onCall = onCall
        return try LineDownload.capture(title, from: ui, library: library) { name in
            try read(ui)
            return transcript(name)
        }
    }

    // spectra-scenario: line-ax-export / Choose a window in the background / Two open windows
    // spectra-scenario: line-ax-export / Background save
    @Test(arguments: [("讀書會", ["讀書會二", "讀書會"]), ("小明", ["小明, 5人"]), (nil, ["小明"]),
                     ("研究, 5人, 8人", ["研究", "研究, 5人, 8人"])] as [(String?, [String?])])
    func anOpenChatIsCaptured(title: String?, open: [String?]) throws {
        let name = title == "研究, 5人, 8人" ? "研究, 5人" : title ?? "小明"
        try withLibrary { library in
            var reads = 0
            let result = try download(title, open: open, to: library) { _ in reads += 1 }
            #expect(result.status == "created" && result.added == 3 && reads == 1)
            #expect(try library.snapshot().chats.map(\.title) == [name])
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
                        case "another chat": ui.all[ui.own] = "讀書會"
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
                try LineDownload.capture("讀書會", from: Fake(["小明"]), library: library) { _ in
                    Issue.record("read another chat")
                    return transcript("讀書會")
                }
            }
        }
    }

    /// The library validates twice: after the read and before it writes.
    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / A change during the capture
    @Test(arguments: [2, 3], ["another chat", "second window"])
    func aChangeBeforeTheSaveSavesNothing(call: Int, event: String) throws {
        for title in ["小明", nil] {
            // Without a name a second window does not matter, as before.
            if title == nil && event == "second window" { continue }
            try withLibrary { library in
                #expect(throws: ReadFailure(event == "another chat" ? "view_changed" : "chat_ambiguous")) {
                    try download(title, open: ["小明"], to: library, onCall: { number, ui in
                        guard number == call else { return }
                        if event == "another chat" { ui.all[0] = "讀書會" } else { ui.all.append("小明, 5人") }
                    })
                }
                #expect(throws: ReadFailure("export_missing")) { try library.snapshot() }
            }
        }
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / A change during the capture
    @Test(arguments: ["小明", nil])
    func messagesOfAnotherChatAreNotSaved(title: String?) throws {
        try withLibrary { library in
            #expect(throws: ReadFailure("view_changed")) {
                try LineDownload.capture(title, from: Fake(["小明"]), library: library) { _ in transcript("讀書會") }
            }
            #expect(throws: ReadFailure("export_missing")) { try library.snapshot() }
        }
    }

    @Test func aCancelledRequestDoesNotStartTheRead() async throws {
        await #expect(throws: CancellationError.self) {
            try await Task {
                try withLibrary { library in
                    _ = try download("小明", open: ["小明"], to: library, read: { _ in
                        Issue.record("read after the request was cancelled")
                    }, onCall: { _, _ in withUnsafeCurrentTask { $0?.cancel() } })
                }
            }.value
        }
    }
}
