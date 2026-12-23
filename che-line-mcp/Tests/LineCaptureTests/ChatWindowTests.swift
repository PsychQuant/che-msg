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
}
