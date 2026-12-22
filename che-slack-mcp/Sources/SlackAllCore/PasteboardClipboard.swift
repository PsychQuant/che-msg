import AppKit

/// `SlackClipboard` on an AppKit pasteboard. The `slack-all` executable
/// passes the user's clipboard, `NSPasteboard.general`; tests pass a private
/// one. There is no default, so nothing reaches the user's clipboard without
/// naming it.
///
/// `@unchecked`: `NSPasteboard` is not marked `Sendable`, but the import
/// uses its clipboard from one task, one call at a time.
public struct PasteboardClipboard: SlackClipboard, @unchecked Sendable {
    private let pasteboard: NSPasteboard

    public init(_ pasteboard: NSPasteboard) { self.pasteboard = pasteboard }

    public func text() -> String? { pasteboard.string(forType: .string) }

    public func clear() { pasteboard.clearContents() }
}
