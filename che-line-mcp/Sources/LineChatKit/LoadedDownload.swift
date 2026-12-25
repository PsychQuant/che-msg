import Foundation
import LineLocalReader
import LineBackgroundKit

package enum LineDownload {
    static func capture(_ title: String?, via ui: any ChatNavigator, library: LoadedLibrary,
                        read: () throws -> LoadedTranscript) throws -> LoadedSummary {
        try Task.checkCancellation()
        return try library.update(read: {
            try ChatSelection.visit(title, via: ui) {
                try Task.checkCancellation()
                let batch = try read()
                guard title == nil || batch.title == title else { throw ReadFailure("view_changed") }
                return batch
            }
        }, validate: {
            try Task.checkCancellation()
            try ui.check()
        })
    }

    /// This is the only download entry point for MCP and plain CLI save.
    /// There is no menu, save-sheet or native database fallback.
    package static func run(chatTitle: String? = nil) throws -> LoadedSummary {
        let chatTitle = chatTitle.map(ChatWindow.name)
        let ui = try AXChatNavigator(title: chatTitle)
        return try capture(chatTitle, via: ui, library: LoadedLibrary()) {
            let title = try ui.selected()
            return try LoadedPane.read(pid: ui.pid, title: title) {
                guard try ui.selected() == title else { throw ReadFailure("view_changed") }
                return try ui.currentList()
            }
        }
    }
}
