import Foundation
import LineLocalReader
import LineBackgroundKit

/// The chat that a download reads. Nothing here can open another one.
protocol OpenChat: AnyObject {
    /// The headers of all open chats, nil when unreadable, and the index of
    /// this one. Throws once LINE has been in the foreground.
    func headers() throws -> (all: [String?], own: Int)
}

package enum LineDownload {
    /// `read` gets the name of the open chat.
    static func capture(_ title: String?, from ui: any OpenChat, library: LoadedLibrary,
                        read: (String?) throws -> LoadedTranscript) throws -> LoadedSummary {
        try Task.checkCancellation()
        /// The name of the open chat, once it is still the one asked for.
        func confirmed() throws -> String? {
            let (all, own) = try ui.headers()
            if let title {
                guard (try? ChatWindow.match(title, in: [all[own]])) != nil else { throw ReadFailure("view_changed") }
                guard try ChatWindow.match(title, in: all) == own else { throw ReadFailure("chat_ambiguous") }
            }
            return all[own].map(ChatWindow.name)
        }
        var open: String?
        return try library.update(read: {
            open = try confirmed()
            try Task.checkCancellation()
            let batch = try read(open)
            guard batch.title == open else { throw ReadFailure("view_changed") }
            return batch
        }, validate: {
            try Task.checkCancellation()
            guard try confirmed() == open else { throw ReadFailure("view_changed") }
        })
    }

    /// This is the only download entry point for MCP and plain CLI save.
    /// There is no menu, save-sheet or native database fallback.
    package static func run(chatTitle: String? = nil) throws -> LoadedSummary {
        let ui = try AXOpenChat(title: chatTitle)
        return try capture(chatTitle, from: ui, library: LoadedLibrary()) { open in
            try LoadedPane.read(pid: ui.pid, title: open) {
                guard try ui.selected() == open else { throw ReadFailure("view_changed") }
                return try ui.currentList()
            }
        }
    }
}
