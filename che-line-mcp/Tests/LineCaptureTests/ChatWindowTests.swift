import Testing
import LineLocalReader
@testable import LineChatKit

struct ChatWindowTests {
    // spectra-scenario: line-ax-export / Choose a window in the background
    // spectra-scenario: line-ax-export / Choose a window in the background / Two open windows
    @Test func onlyUseTheExactOpenWindow() throws {
        let rooms = ["讀書會", "讀書會二"]
        #expect(try ChatWindow.select(rooms, title: "讀書會", titleOf: { $0 }) == rooms[0])
        #expect(try ChatWindow.select(rooms, title: "讀書會二", titleOf: { $0 }) == rooms[1])
        #expect(try ChatWindow.select([7], title: nil, titleOf: { _ in
            Issue.record("no request to read a title")
            return nil
        }) == 7)
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows
    @Test func neverPickAnotherChatAsFallback() {
        for title in [" ", "讀書", "讀書會二", "讀書會\n", "讀書會 "] {
            #expect(throws: ReadFailure.self) {
                try ChatWindow.select(["讀書會"], title: title, titleOf: { $0 })
            }
        }
        #expect(throws: ReadFailure("chat_ambiguous")) {
            try ChatWindow.select([4, 2], title: "讀書會", titleOf: { _ in "讀書會" })
        }
        #expect(throws: ReadFailure.self) {
            try ChatWindow.select([4, 2], title: nil, titleOf: { _ in nil })
        }
        #expect(throws: ReadFailure.self) {
            try ChatWindow.select([1], title: "讀書會", titleOf: { _ in nil })
        }
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / Open chats and the answer
    @Test(arguments: [
        ([], "chat_window_not_found"), (["小明"], "chat_window_not_found"), (["小明", "讀書會二"], "chat_window_not_found"),
        (["讀書會", "讀書會"], "chat_ambiguous"),
        ([nil], "chat_title_unavailable"), (["小明", nil], "chat_title_unavailable"),
    ] as [([String?], String)])
    func aNameThatIsNotOpenExactlyOnceIsRefused(open: [String?], reason: String) {
        #expect(throws: ReadFailure(reason)) { try ChatWindow.select(open, title: "讀書會", titleOf: { $0 }) }
    }

    // spectra-scenario: line-ax-export / Reject ambiguous or changed windows / Open chats and the answer
    @Test func anUnreadableWindowDoesNotHideTheNamedOne() throws {
        #expect(try ChatWindow.select([nil, "讀書會"], title: "讀書會, 5人", titleOf: { $0 }) == "讀書會")
    }
}
