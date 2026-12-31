import Foundation
import CheMCPKit

extension ToolArguments {
    /// `id`, or nil when omitted.
    func optionalID(_ name: String, _ meaning: String) throws(ToolFailure) -> String? {
        switch values[name] {
        case nil, .null?: return nil
        case let .string(value)? where Self.isSlackID(value): return value
        default:
            throw ToolFailure("\(name) must be \(meaning): a Slack id made of capital letters and digits; a name such as "
                              + "#general is not accepted.")
        }
    }

    /// `true` or `false`; false when omitted.
    func flag(_ name: String) throws(ToolFailure) -> Bool {
        switch values[name] {
        case nil, .null?: return false
        case let .bool(value)?: return value
        default: throw ToolFailure("\(name) must be true or false.")
        }
    }

    /// 1 to `limit` Slack ids, each kept once; nil when omitted.
    func optionalIDs(_ name: String, limit: Int) throws(ToolFailure) -> [String]? {
        let refusal = ToolFailure("\(name) must be a list of 1 to \(limit) file ids, such as F0123ABCD.")
        switch values[name] {
        case nil, .null?: return nil
        case let .array(items)?:
            guard (1...limit).contains(items.count) else { throw refusal }
            var ids: [String] = []
            for item in items {
                guard case let .string(id) = item, Self.isSlackID(id) else { throw refusal }
                if !ids.contains(id) { ids.append(id) }
            }
            return ids
        default: throw refusal
        }
    }
}

/// Which files of a workspace a call is about; the same for `list_files`
/// and `save_files`.
struct FileFilter: Equatable, Sendable {
    /// Nil for the whole workspace.
    let conversationID: String?
    let includeDirectMessages: Bool

    init(_ args: ToolArguments) throws(ToolFailure) {
        conversationID = try args.optionalID("conversation_id", SlackToolHandler.conversationIDMeaning)
        includeDirectMessages = try args.flag("include_direct_messages")
    }

    private init(conversationID: String?, includeDirectMessages: Bool) {
        self.conversationID = conversationID
        self.includeDirectMessages = includeDirectMessages
    }

    /// What omitted arguments mean.
    static let wholeWorkspace = FileFilter(conversationID: nil, includeDirectMessages: false)

    /// Whether files shared only in direct messages are left out. A
    /// conversation asked for by its id is wanted, whatever it is.
    var leavesDirectMessagesOut: Bool { conversationID == nil && !includeDirectMessages }

    /// Whether files are left out when their place cannot be told.
    var needsPlace: Bool { conversationID != nil || !includeDirectMessages }
}
