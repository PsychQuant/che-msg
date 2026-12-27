import Foundation

/// The sections of a conversation in the order they were read, from its start down.
struct Capture {
    var sections: [PageReply]
    /// Why the reading stopped before the end; nil when it did not.
    var interruption: String?
}

/// Reads a conversation from its start to its end. It only scrolls and reads.
struct ConversationReader {
    let page: any ConversationPage
    let thread: String
    let partner: String
    /// Waits after a scroll, so that the page can load and render.
    let pause: () -> Void
    let progress: (String) -> Void

    /// Down by this much of the area's height, so that a message up to a fifth of it high is read twice and
    /// one that a section lacks is noticed (ConversationArchive.seamProblems).
    private static let step = (share: 0.4, most: 450.0)
    /// Readings in a row with the same height that count as the top: more when the profile card is missing,
    /// because older messages may still be loading.
    private static let steadyReadings = (withCard: 3, withoutCard: 10)
    /// Only against a page that never settles.
    private static let mostSteps = 20_000

    static func waitingTime() -> TimeInterval { .random(in: 1.6...3.2) }

    /// Throws when nothing could be read. What stops the reading later is in the result.
    func read() throws -> Capture {
        try climbToStart()
        var sections: [PageReply] = []
        do {
            while sections.count < Self.mostSteps {
                let section = try request(.read)
                sections.append(section)
                progress("已讀 \(sections.count) 段")
                if section.isAtBottom { return Capture(sections: sections) }
                let position = min(0, section.scrollTop + min(Self.step.most, section.clientHeight * Self.step.share))
                guard try request(.scroll, position).scrollTop > section.scrollTop else {
                    return Capture(sections: sections, interruption: "頁面不再往下捲")
                }
                pause()
            }
            return Capture(sections: sections, interruption: "超過 \(Self.mostSteps) 段")
        } catch let error where !sections.isEmpty {
            return Capture(sections: sections, interruption: "\(error)")
        }
    }

    private func climbToStart() throws {
        var state = try request(.state)
        var steady = 0
        for step in 1...Self.mostSteps {
            _ = try request(.scroll, -state.scrollHeight)
            pause()
            let next = try request(.state)
            if next.scrollHeight > next.clientHeight + 2, next.isAtBottom { throw PageError.didNotScrollUp }
            steady = next.scrollHeight == state.scrollHeight && next.isAtTop ? steady + 1 : 0
            state = next
            if step % 10 == 0 { progress("往上捲到對話開頭：第 \(step) 次") }
            let needed = state.profileCard == nil ? Self.steadyReadings.withoutCard : Self.steadyReadings.withCard
            if steady >= needed { return }
        }
    }

    private func request(_ action: PageRequest.Action, _ position: Double? = nil) throws -> PageReply {
        let reply = try page.reply(to: PageRequest(action: action, thread: thread, position: position))
        guard reply.partner == partner else { throw PageError.otherPartner(expected: partner, found: reply.partner) }
        return reply
    }
}
