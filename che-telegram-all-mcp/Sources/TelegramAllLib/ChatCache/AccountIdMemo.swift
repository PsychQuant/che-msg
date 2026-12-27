/// The user id of the account a TDLib client is logged in to, asked for once (capability
/// telegram-chat-cache; PsychQuant/che-msg#100). Lives as long as the client: a logout releases both. Only
/// an answer is remembered; after a failure the next call asks again.
actor AccountIdMemo {
    private var known: Int64?
    private var asking: Task<Int64?, Never>?

    /// Calls made while the first one waits share its answer.
    func value(_ ask: @escaping @Sendable () async -> Int64?) async -> Int64? {
        if let known { return known }
        if let asking { return await asking.value }
        let task = Task { await ask() }
        asking = task
        let answer = await task.value
        known = answer
        asking = nil
        return answer
    }
}
