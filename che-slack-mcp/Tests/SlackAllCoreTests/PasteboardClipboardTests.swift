import AppKit
import Testing
import SlackAllCore

/// The AppKit clipboard that `slack-all auth import` uses, on a private
/// pasteboard with a unique name. The user's clipboard, `.general`, is never
/// opened here.
@Suite("The system clipboard, on a private pasteboard")
final class PasteboardClipboardTests {
    let pasteboard = NSPasteboard.withUniqueName()

    deinit { pasteboard.releaseGlobally() }

    /// Puts `text` on the private pasteboard, as if the user copied it.
    /// Without a window system (a session over ssh only) there may be no
    /// pasteboard to write to: that fails the test with its reason, so it
    /// cannot pass without having checked anything.
    func copy(_ text: String) throws {
        pasteboard.clearContents()
        try #require(pasteboard.setString(text, forType: .string),
                     "a private pasteboard could not be written; is this session without a window system?")
    }

    @Test("text() is the copied text, non-ASCII included")
    func readsText() throws {
        try copy("[{\"name\":\"日本語チーム\"}]")

        #expect(PasteboardClipboard(pasteboard).text() == "[{\"name\":\"日本語チーム\"}]")
    }

    @Test("clear() leaves no text, so what the user copied can no longer be pasted")
    func clears() throws {
        try copy("xoxc-fake-token")
        let clipboard = PasteboardClipboard(pasteboard)

        clipboard.clear()

        #expect(clipboard.text() == nil)
        #expect(pasteboard.string(forType: .string) == nil)
        #expect(pasteboard.types?.isEmpty ?? true)
    }

    @Test("something copied that is not text reads as nil")
    func notText() throws {
        try copy("text first, so that a missing pasteboard is noticed")
        pasteboard.clearContents()
        try #require(pasteboard.setData(Data([0x89, 0x50, 0x4E, 0x47]), forType: .png))

        #expect(PasteboardClipboard(pasteboard).text() == nil)
    }
}
