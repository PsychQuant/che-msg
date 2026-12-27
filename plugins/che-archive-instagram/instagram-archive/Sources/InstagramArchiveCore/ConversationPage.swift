import Foundation

/// What the page script is asked to do (`scripts/instagram-page.js`).
struct PageRequest: Encodable, Equatable {
    enum Action: String, Encodable { case state, scroll, read }

    let action: Action
    let thread: String
    var position: Double?
}

/// One element of the message area. `y` is its position in the conversation, which does not change while
/// the area scrolls; `dl` and `dr` are its distances from the left and right edge.
struct PageItem: Decodable, Equatable {
    enum Kind: String, Decodable { case text, image, link }

    var kind: Kind
    var text: String
    var href: String?
    var y: Double
    var height: Double
    var dl: Double
    var dr: Double
    /// The text is the whole text of a button.
    var button: Bool
}

/// What the page script answers. `scrollTop` is 0 at the bottom of the area and negative above it.
struct PageReply: Decodable, Equatable {
    var partner: String
    var scrollTop: Double
    var scrollHeight: Double
    var clientHeight: Double
    /// Position of the card with the partner's profile, which is only at the start of a conversation.
    var profileCard: Double?
    var items: [PageItem]?

    var isAtTop: Bool { scrollTop <= clientHeight - scrollHeight + 2 }
    var isAtBottom: Bool { scrollTop >= -2 }
}

enum PageError: Error, Equatable, CustomStringConvertible {
    /// The page script found something other than what it expects; the code is its own.
    case page(String)
    case otherPartner(expected: String, found: String)
    case didNotScrollUp
    case unreadable(String)
    case safariBrowser(String)

    var description: String {
        switch self {
        case .page(let code): "頁面和預期的不同（\(code)）：\(Self.explanation(of: code))"
        case .otherPartner(let expected, let found): "這個分頁的對象是 \(found)，不是 \(expected)。"
        case .didNotScrollUp: "訊息區沒有往上捲，讀到的不會是整段對話。"
        case .unreadable(let detail): "讀不懂頁面腳本的回覆：\(detail)"
        case .safariBrowser(let detail): "safari-browser 失敗：\(detail)"
        }
    }

    private static func explanation(of code: String) -> String {
        switch code {
        case "other-page": "分頁不在指定的對話上。"
        case "no-message-area": "找不到訊息區。Instagram 可能改版了，或頁面還沒載入完。"
        case "several-message-areas": "符合條件的訊息區不只一個。Instagram 可能改版了。"
        case "no-partner": "標題列沒有對方的帳號連結。群組對話不支援；一對一對話出現這個訊息時，Instagram 可能改版了。"
        case "several-partners": "標題列連到不只一個帳號。群組對話不支援。"
        default: "沒有說明。"
        }
    }
}

/// A page with an open conversation. The tests put a made-up page here.
protocol ConversationPage {
    func reply(to request: PageRequest) throws -> PageReply
}

/// The page script, one JavaScript function that takes a request.
struct PageScript {
    let source: String

    init(contentsOf file: URL) throws { source = try String(contentsOf: file, encoding: .utf8) }

    func expression(for request: PageRequest) throws -> String {
        let encoder = JSONEncoder()
        encoder.outputFormatting = .sortedKeys
        return "\(source)(\(String(decoding: try encoder.encode(request), as: UTF8.self)))"
    }

    static func decode(_ reply: String) throws -> PageReply {
        struct Failure: Decodable { let error: String }
        let data = Data(reply.utf8)
        if let failure = try? JSONDecoder().decode(Failure.self, from: data) { throw PageError.page(failure.error) }
        do {
            return try JSONDecoder().decode(PageReply.self, from: data)
        } catch {
            // The reply can hold messages, so it is not shown.
            throw PageError.unreadable(reply.isEmpty ? "沒有回覆" : "格式不對")
        }
    }
}
