import Foundation
import LineLocalReader
import LineBackgroundKit

/// The chat that a download reads. Nothing here can open another one.
protocol OpenChat: AnyObject {
    /// Throws once LINE has been in the foreground.
    func check() throws
    /// The name of the open chat, after `check`.
    func selected() throws -> String?
}

package enum LineDownload {
    static func capture(_ title: String?, from ui: any OpenChat, library: LoadedLibrary,
                        read: () throws -> LoadedTranscript) throws -> LoadedSummary {
        try Task.checkCancellation()
        return try library.update(read: {
            let open = try ui.selected()
            guard title == nil || open == title else { throw ReadFailure("view_changed") }
            let batch = try read()
            guard try ui.selected() == open, title == nil || batch.title == title else { throw ReadFailure("view_changed") }
            return batch
        }, validate: {
            try Task.checkCancellation()
            try ui.check()
        })
    }

    /// This is the only download entry point for MCP and plain CLI save.
    /// There is no menu, save-sheet or native database fallback.
    package static func run(chatTitle: String? = nil) throws -> LoadedSummary {
        let chatTitle = chatTitle.map(ChatWindow.name)
        let ui = try AXOpenChat(title: chatTitle)
        return try capture(chatTitle, from: ui, library: LoadedLibrary()) {
            let title = try ui.selected()
            return try LoadedPane.read(pid: ui.pid, title: title) {
                guard try ui.selected() == title else { throw ReadFailure("view_changed") }
                return try ui.currentList()
            }
        }
    }
}
