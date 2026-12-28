import Testing
import LineLocalReader
@testable import LineChatKit

struct ChatWindowTests {
    // spectra-scenario: line-ax-export / Choose a window in the background
    // spectra-scenario: line-ax-export / Choose a window in the background / Two open windows
    @Test func onlyUseTheExactOpenWindow() throws {
        let rooms = ["讀書會", "讀書會二"]
        #expect(try ChatWindow.select(rooms, title: "讀書會", headerOf: { $0 }) == rooms[0])
        #expect(try ChatWindow.select(rooms, title: "讀書會二", headerOf: { $0 }) == rooms[1])
        #expect(try ChatWindow.select([7], title: nil, headerOf: { _ in
            Issue.record("no request to read a title")
            return nil
        }) == 7)
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows
    @Test func neverPickAnotherChatAsFallback() {
        for title in [" ", "讀書", "讀書會二", "讀書會\n", "讀書會 "] {
            #expect(throws: ReadFailure.self) {
                try ChatWindow.select(["讀書會"], title: title, headerOf: { $0 })
            }
        }
        #expect(throws: ReadFailure("chat_ambiguous")) {
            try ChatWindow.select([4, 2], title: "讀書會", headerOf: { _ in "讀書會" })
        }
        #expect(throws: ReadFailure.self) {
            try ChatWindow.select([4, 2], title: nil, headerOf: { _ in nil })
        }
        #expect(throws: ReadFailure.self) {
            try ChatWindow.select([1], title: "讀書會", headerOf: { _ in nil })
        }
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / Open chats and the answer
    @Test(arguments: [
        ([], "chat_window_not_found"), (["小明"], "chat_window_not_found"), (["小明", "讀書會二"], "chat_window_not_found"),
        (["讀書會", "讀書會"], "chat_ambiguous"),
        ([nil], "chat_title_unavailable"), (["小明", nil], "chat_title_unavailable"),
    ] as [([String?], String)])
    func aNameThatIsNotOpenExactlyOnceIsRefused(open: [String?], reason: String) {
        #expect(throws: ReadFailure(reason)) { try ChatWindow.select(open, title: "讀書會", headerOf: { $0 }) }
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / Open chats and the answer
    @Test func anUnreadableWindowDoesNotHideTheNamedOne() throws {
        #expect(try ChatWindow.select([nil, "讀書會"], title: "讀書會, 5人", headerOf: { $0 }) == "讀書會")
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / A name that ends like a member count
    @Test(arguments: [
        (["研究", "研究, 5人, 8人"], "研究, 5人", 1), (["研究", "研究, 5人, 8人"], "研究, 5人, 8人", 1),
        (["研究", "研究, 5人, 8人"], "研究", 0), (["研究, 5人", "小明"], "研究, 5人", 0), (["小明", "研究, 6人"], "研究, 5人", 1),
        (["研究, 5人", "研究, 5人, 8人"], "研究, 5人", nil), (["研究, 6人", "研究, 5人, 8人"], "研究, 5人", nil),
    ] as [([String], String, Int?)])
    func theWholeGivenNameComesFirst(open: [String], title: String, index: Int?) throws {
        if let index {
            #expect(try ChatWindow.select(Array(open.indices), title: title, headerOf: { open[$0] }) == index)
        } else {
            #expect(throws: ReadFailure("chat_ambiguous")) { try ChatWindow.select(open, title: title, headerOf: { $0 }) }
        }
    }

    @Test func eachTitleIsReadOnce() {
        var reads = 0
        #expect(throws: ReadFailure("chat_title_unavailable")) {
            try ChatWindow.select([0], title: "讀書會", headerOf: { _ in
                reads += 1
                return reads == 1 ? nil : "讀書會"
            })
        }
        #expect(reads == 1)
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / LINE without a window
    @Test func onlyAReadListOfWindowsCanBeEmpty() throws {
        let none = try ChatWindow.listed([String](), named: true)
        #expect(throws: ReadFailure("chat_window_not_found")) { try ChatWindow.select(none, title: "讀書會", headerOf: { $0 }) }
        for (windows, named) in [(nil, true), (nil, false), ([], false), (Array(repeating: "小明", count: 13), true)] as [([String]?, Bool)] {
            #expect(throws: ReadFailure("window_unconfirmed")) { try ChatWindow.listed(windows, named: named) }
        }
    }
}
