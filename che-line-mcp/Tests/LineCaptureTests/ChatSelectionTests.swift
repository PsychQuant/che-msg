import Foundation
import LineLocalReader
import Testing
@testable import LineChatKit

struct ChatSelectionTests {
    final class Fake: ChatNavigator {
        var title = "A"
        var choices = ["A", "B"]
        var active = false
        var log = [String]()
        var failRestore = false
        var stillLoading = false
        /// The chat a press opens instead of the one asked for.
        var opensInstead: String?
        func check() throws {
            if active { throw ReadFailure("line_activated") }
        }
        func selected() throws -> String? {
            try check()
            log.append("verify " + title)
            return title
        }
        func validatePair(original: String, target: String) throws {
            for name in [original, target] where choices.filter({ $0 == name }).count != 1 {
                throw ReadFailure("chat_ambiguous")
            }
        }
        func select(_ name: String, from expected: String) throws {
            try check()
            guard title == expected else { throw ReadFailure("view_changed") }
            log.append("select " + name)
            if failRestore && name == "A" { throw ReadFailure("restore_unconfirmed") }
            if name != "A", let other = opensInstead {
                title = other
                throw OtherChatOpened(title: other)
            }
            if !stillLoading { title = name }
        }
        func capture() -> Int {
            log.append("capture " + title)
            return 2
        }
    }

    // spectra-scenario: line-ax-export / Restore the original conversation
    // spectra-scenario: line-ax-export / Restore the original conversation / Switch then restore
    @Test func restoredAfterBothSuccessAndFailure() throws {
        for fail in [false, true] {
            let ui = Fake()
            let result = Result {
                try ChatSelection.visit("B", via: ui) {
                    let count = ui.capture()
                    if fail { throw ReadFailure("history_gap") }
                    return count
                }
            }
            if fail { #expect(throws: ReadFailure("history_gap")) { try result.get() } }
            else { #expect(try result.get() == 2) }
            #expect(ui.title == "A")
            #expect(ui.log == ["verify A", "select B", "verify B", "capture B", "verify B", "select A", "verify A"])
        }
    }

    // spectra-scenario: line-ax-export / Respect manual intervention
    @Test func avoidTakingControlAfterInterruption() {
        for manual in [false, true] {
            let ui = Fake()
            #expect(throws: ReadFailure.self) {
                try ChatSelection.visit("B", via: ui) {
                    if manual { ui.title = "C" } else { ui.active = true }
                }
            }
            #expect(!ui.log.contains("select A"))
        }
    }

    // spectra-scenario: line-ax-export / The pressed row belongs to another name / Another reading of the pressed row
    @Test func anotherReadingOfThePressedRowIsUndone() {
        let ui = Fake()
        ui.choices = ["A", "讀書會"]
        ui.opensInstead = "讀書會, 二"
        #expect(throws: ReadFailure("other_chat_opened")) {
            try ChatSelection.visit("讀書會", via: ui) { ui.capture() }
        }
        #expect(ui.log == ["verify A", "select 讀書會", "select A", "verify A"])
        ui.log = []
        ui.failRestore = true
        #expect(throws: ReadFailure("restore_unconfirmed")) {
            try ChatSelection.visit("讀書會", via: ui) { ui.capture() }
        }
        #expect(!ui.log.contains { $0.hasPrefix("capture") })
    }

    @Test func noSelectionIfOriginalOrTargetIsAmbiguousOrNotReady() {
        for options in [["A", "B", "B"], ["B"], ["A", "C"]] {
            let ui = Fake()
            ui.choices = options
            #expect(throws: ReadFailure.self) { try ChatSelection.visit("B", via: ui) { ui.capture() } }
            #expect(ui.log == ["verify A"])
        }
        let ui = Fake()
        ui.stillLoading = true
        #expect(throws: ReadFailure.self) { try ChatSelection.visit("B", via: ui) { ui.capture() } }
        #expect(!ui.log.contains("capture A"))
    }

    // spectra-scenario: line-ax-export / Background save
    @Test func switchReadRestoreThenCommitTheSelectedChatOnly() throws {
        let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent(UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false,
                                               attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: root) }
        let library = LoadedLibrary(root: root)
        let ui = Fake()
        let batch = LoadedTranscript([BackgroundRow("合成的第一筆訊息", minute: 500),
                                      BackgroundRow("合成的第二筆訊息", minute: 501),
                                      BackgroundRow("合成的第三筆訊息", minute: 502)], title: "B")
        ui.failRestore = true
        #expect(throws: ReadFailure("restore_unconfirmed")) {
            try LineDownload.capture("B", via: ui, library: library) { batch }
        }
        #expect(throws: ReadFailure("export_missing")) { try library.snapshot() }
        ui.title = "A"
        ui.failRestore = false
        let result = try LineDownload.capture("B", via: ui, library: library) {
            #expect(ui.title == "B")
            return batch
        }
        #expect(ui.title == "A")
        #expect(result.added == 3 && result.status == "created")
        #expect(try library.snapshot().chats.first?.title == "B")
    }

    @Test func noUnnecessarySwitchOrSecondCaptureOnFailure() throws {
        for title: String? in [nil, "A"] {
            let ui = Fake()
            #expect(try ChatSelection.visit(title, via: ui) { ui.capture() } == 2)
            #expect(!ui.log.contains(where: { $0.hasPrefix("select ") }))
        }
        let ui = Fake()
        ui.failRestore = true
        #expect(throws: ReadFailure("restore_unconfirmed")) { try ChatSelection.visit("B", via: ui) { ui.capture() } }
        #expect(ui.log.filter { $0 == "capture B" }.count == 1)
    }
}
