import Foundation

/// The answer of `createGroup` once TDLib has created the group (PsychQuant/che-msg#172).
///
/// The chat is read back with a second request. When only that request fails, the group exists
/// all the same: an error would make the caller create it a second time.
enum CreatedGroup {
    /// The fields `read` gives, or, when it fails, the chat id and a `note` with the reason.
    static func fields(chatId: Int64, read: () async throws -> [String: Any]) async -> [String: Any] {
        do {
            return try await read()
        } catch {
            return ["id": chatId, "note": note(error)]
        }
    }

    /// The reason comes last: that of a closing session says "no request was sent", which on its
    /// own reads as if there were no group.
    private static func note(_ error: Error) -> String {
        "The group was created, and id is its chat id. Do not create it again: that makes a second group. "
            + "Only reading its details back failed: \(error.localizedDescription)"
    }
}
