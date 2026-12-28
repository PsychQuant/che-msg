import Foundation
@preconcurrency import TDLibKit

/// A user TDLib did not add to a chat (PsychQuant/che-msg#185).
public struct MemberNotAddedError: LocalizedError, Equatable {
    public let chatId: Int64
    public let userId: Int64
    /// Whether a Telegram Premium subscription would have allowed adding the user.
    public let premiumWouldAllow: Bool

    public var errorDescription: String? {
        "User \(userId) was not added to chat \(chatId). Telegram gives no reason; "
            + "the user's privacy settings may not allow it."
            + (premiumWouldAllow ? " A Telegram Premium subscription would have allowed it." : "")
    }
}

/// The users TDLib lists as not added. It does so in a successful answer, so that nothing but this
/// list says that they are missing (PsychQuant/che-msg#185).
enum MembersNotAdded {
    /// Throws when the one user that was to be added is listed.
    static func check(_ notAdded: FailedToAddMembers, chatId: Int64) throws {
        guard let user = notAdded.failedToAddMembers.first else { return }
        throw MemberNotAddedError(chatId: chatId, userId: user.userId, premiumWouldAllow: user.premiumWouldAllowInvite)
    }

    /// The answer about a new group, with the listed users under `not_added`; unchanged when there
    /// are none. Not an error: the group exists, and a second call would make a second one.
    static func list(_ notAdded: FailedToAddMembers, in group: [String: Any]) -> [String: Any] {
        guard !notAdded.failedToAddMembers.isEmpty else { return group }
        let users: [[String: Any]] = notAdded.failedToAddMembers.map {
            ["user_id": $0.userId, "premium_would_allow": $0.premiumWouldAllowInvite]
        }
        return group.merging(["not_added": users]) { $1 }
    }
}
