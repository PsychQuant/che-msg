import ApplicationServices
import Foundation
import LineLocalReader

package struct ChatListResult: Encodable, Sendable {
    package struct Item: Encodable, Equatable, Sendable {
        package let title: String
        /// Whether exactly one row can have this title, as the download asks.
        package let unique: Bool
        /// False when the name may go on after `title`: the row then has a
        /// `, ` that belongs to the name or to the last message.
        package let wholeName: Bool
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
        let titled = rows.compactMap { $0 }.filter { !$0.isEmpty }
        let readable = titled.compactMap { labels in name(labels).map { (name: $0, labels: labels) } }
        let wanted = key(query)
        let matches = wanted.isEmpty ? [] : readable.filter { key($0.name).contains(wanted) }
        let items = matches.prefix(limit).map { match in
            // The download drops a member count from its title first.
            let title = ChatWindow.name(from: match.name)
            func fits(_ labels: [String]) -> Bool { labels.allSatisfy { ChatWindow.row($0, canBe: title) } }
            return ChatListResult.Item(title: match.name,
                                       unique: ChatWindow.validTitle(title) && fits(match.labels) && titled.filter(fits).count == 1,
                                       wholeName: match.labels.allSatisfy(ChatWindow.listsWholeName))
        }
        let unreadable = rows.count - readable.count
        let open = readable.count { !$0.labels.allSatisfy(ChatWindow.listsWholeName) }
        return ChatListResult(status: matches.isEmpty ? "not_found" : "found", items: items, matchCount: matches.count,
                              rowCount: rows.count, unreadableRowCount: unreadable,
                              partial: unreadable + open > 0 || items.count < matches.count,
                              message: matches.isEmpty && unreadable + open > 0 ? missed(unreadable, open) : nil)
    }

    private static func missed(_ unreadable: Int, _ open: Int) -> String {
        "清單有 \(unreadable) 列讀不到名稱，\(open) 列只看得到「, 」之前的部分，找不到不代表沒有這個聊天室。可以在 LINE 裡只打開那個聊天室，再不指定名稱執行 download_chat_history。"
    }

    /// The name all titles of the row agree on.
    private static func name(_ labels: [String]) -> String? {
        let names = Set(labels.map(ChatWindow.listedName))
        guard names.count == 1, let name = names.first,
              !name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        return name
    }

    private static func key(_ text: String) -> String {
        String(text.folding(options: [.caseInsensitive, .widthInsensitive], locale: nil).filter { !$0.isWhitespace })
    }

    package static func search(query: String, limit: Int) throws -> ChatListResult {
        let deadline = ContinuousClock.now + .seconds(10)
        let failure = ReadFailure("chat_list_unavailable")
        func check() throws {
            try Task.checkCancellation()
            guard ContinuousClock.now < deadline else { throw failure }
        }
        let ui = try AXClient()
        guard let windows = AX.attribute(ui.app, kAXWindowsAttribute) as? [AXUIElement], windows.count <= 12
        else { throw failure }
        let controls = ChatControls<AXUIElement>.live
        let lists = windows.filter { ui.belongsToLine($0) && AX.role($0) == kAXWindowRole }
            .compactMap(controls.sidebar(in:))
        guard lists.count == 1, let list = lists.first, let rows = AX.listRows(list) else { throw failure }
        let titles = try controls.rowTitles(rows, check: check)
        try check()
        guard !titles.isEmpty else { throw failure }
        return search(titles, query: query, limit: limit)
    }
}
