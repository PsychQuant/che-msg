import ApplicationServices
import Foundation
import LineLocalReader

package struct ChatListResult: Encodable, Sendable {
    package struct Item: Encodable, Equatable, Sendable {
        package let title: String
        /// Whether `download_chat_history` finds one row for this title.
        package let selectable: Bool
    }

    package let source = "line-chat-list"
    package let accessPath = "accessibility"
    package let status: String
    package let items: [Item]
    package let matchCount: Int
    package let rowCount: Int
    package let unreadableRowCount: Int
    package let partial: Bool
    /// What to do when nothing was found but some rows had no name to compare.
    package let message: String?
}

/// Finds whole chat names from a part of one. Reads row titles only: no
/// press, no selection, no message pane, and no need for LINE to stay in
/// the background.
package enum ChatList {
    /// `rows` holds the titles of each row, nil or empty when unreadable.
    package static func search(_ rows: [[String]?], query: String, limit: Int) -> ChatListResult {
        let readable = rows.compactMap { labels in labels.flatMap(name).map { (name: $0, labels: labels ?? []) } }
        let wanted = key(query)
        let matches = wanted.isEmpty ? [] : readable.filter { key($0.name).contains(wanted) }
        let items = matches.prefix(limit).map { match in
            // The download drops a member count from its title first.
            let title = ChatWindow.name(from: match.name)
            let fits = readable.filter { row in row.labels.allSatisfy { ChatWindow.row($0, canBe: title) } }
            let own = match.labels.allSatisfy { ChatWindow.row($0, canBe: title) }
            return ChatListResult.Item(title: match.name,
                                       selectable: ChatWindow.validTitle(title) && own && fits.count == 1)
        }
        let unreadable = rows.count - readable.count
        return ChatListResult(status: matches.isEmpty ? "not_found" : "found", items: items, matchCount: matches.count,
                              rowCount: rows.count, unreadableRowCount: unreadable,
                              partial: unreadable > 0 || items.count < matches.count,
                              message: matches.isEmpty && unreadable > 0 ? missed(unreadable) : nil)
    }

    private static func missed(_ rows: Int) -> String {
        "清單有 \(rows) 列讀不到名稱，找不到不代表沒有這個聊天室。可以在 LINE 裡打開那個聊天室，再不指定名稱執行 download_chat_history。"
    }

    /// The name every title of the row fits, never a guess past the first
    /// `, ` unless a member count marks where the name ends.
    private static func name(_ labels: [String]) -> String? {
        guard let first = labels.first else { return nil }
        let name = ChatWindow.listedName(first)
        guard !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty,
              labels.allSatisfy({ ChatWindow.row($0, canBe: name) }) else { return nil }
        return name
    }

    private static func key(_ text: String) -> String {
        String(text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil).filter { !$0.isWhitespace })
    }

    package static func search(query: String, limit: Int) throws -> ChatListResult {
        let ui = try AXClient()
        let failure = ReadFailure("chat_list_unavailable")
        guard let windows = AX.attribute(ui.app, kAXWindowsAttribute) as? [AXUIElement], windows.count <= 12
        else { throw failure }
        let controls = ChatControls<AXUIElement>.live
        let lists = windows.filter { ui.belongsToLine($0) && AX.role($0) == kAXWindowRole }
            .compactMap(controls.sidebar(in:))
        guard lists.count == 1, let list = lists.first, let rows = AX.listRows(list) else { throw failure }
        let deadline = ContinuousClock.now + .seconds(10)
        let titles = try controls.rowTitles(rows) {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw failure }
        }
        return search(titles, query: query, limit: limit)
    }
}
