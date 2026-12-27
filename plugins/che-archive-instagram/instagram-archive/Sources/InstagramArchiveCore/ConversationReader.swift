import Foundation

/// The sections of a conversation in the order they were read, from its start down.
struct Capture {
    var sections: [PageReply]
    /// Why the reading stopped before the end; nil when it did not.
    var interruption: String?
    /// Why the first section may not be the start; nil when the climb to it settled.
    var climbProblem: String?
    /// The heights that the replies to the scrolls between the sections gave.
    var scrollHeights: [Double] = []

    /// Whether a part between the first and the last section was on the screen in only one reading, by where
    /// the readings were and not by where they were meant to be. One that lacks a message there goes unnoticed.
    var hasPartReadOnce: Bool {
        // Two readings of one place can differ by fractions of a pixel.
        let tolerance = 4.0
        let edges = sections.flatMap { [$0.scrollTop, $0.scrollTop + $0.clientHeight] }.sorted()
        return zip(edges, edges.dropFirst()).contains { top, bottom in
            bottom - top > tolerance
                && sections.count { $0.scrollTop <= top && $0.scrollTop + $0.clientHeight >= bottom } == 1
        }
    }
}

/// Reads a conversation from its start to its end. It only scrolls and reads.
struct ConversationReader {
    let page: any ConversationPage
    let thread: String
    let partner: String
    /// Waits after a scroll, so that the page can load and render.
    let pause: () -> Void
    let progress: (String) -> Void

    /// Down by this much of the area's height: less than half, so that everything between the two ends is on the
    /// screen in two sections and one that lacks it is noticed (ConversationArchive.seamProblems). The first
    /// and the last section are read twice for the same reason. Where the page really was is checked afterwards
    /// (Capture.hasPartReadOnce).
    private static let step = (share: 0.4, most: 450.0)
    /// Readings in a row at the top with the same height that count as the start: more when not all of them
    /// show the profile card, because older messages may still be loading.
    private static let steadyReadings = (withCard: 3, atAll: 10)
    /// Only against a page that never settles.
    var mostSteps = 20_000

    static func waitingTime() -> TimeInterval { .random(in: 1.6...3.2) }

    /// Throws when nothing could be read. What stops the reading later is in the result.
    func read() throws -> Capture {
        let settled = try climbToStart()
        var capture = Capture(sections: [])
        if !settled { capture.climbProblem = "往上捲了 \(mostSteps) 次，訊息區還沒有停止變動" }
        do {
            func read() throws -> PageReply {
                let section = try request(.read)
                capture.sections.append(section)
                progress("已讀 \(capture.sections.count) 段")
                return section
            }
            _ = try read()
            pause()
            var section = try read()
            while capture.sections.count < mostSteps {
                if section.isAtBottom {
                    pause()
                    _ = try read()
                    return capture
                }
                let before = section.scrollTop
                let scrolled = try request(.scroll, min(0, before + min(Self.step.most, section.clientHeight * Self.step.share)))
                capture.scrollHeights.append(scrolled.scrollHeight)
                pause()
                section = try read()
                if section.scrollTop <= before {
                    capture.interruption = "頁面不再往下捲"
                    return capture
                }
            }
            capture.interruption = "超過 \(mostSteps) 段"
        } catch let error where !capture.sections.isEmpty {
            capture.interruption = "\(error)"
        }
        return capture
    }

    /// Whether the area stood still at its top. When it did not, more may be above.
    private func climbToStart() throws -> Bool {
        var state = try request(.state)
        var steady = (withCard: 0, atAll: 0)
        for step in 1...mostSteps {
            _ = try request(.scroll, -state.scrollHeight)
            pause()
            let next = try request(.state)
            let settled = next.scrollHeight == state.scrollHeight
            // A higher area is tried again first: before it grew, there may have been nothing to scroll.
            if settled, next.scrollHeight > next.clientHeight + 2, next.isAtBottom { throw PageError.didNotScrollUp }
            steady.atAll = settled && next.isAtTop ? steady.atAll + 1 : 0
            steady.withCard = settled && next.isAtTop && next.profileCard != nil ? steady.withCard + 1 : 0
            state = next
            if step % 10 == 0 { progress("往上捲到對話開頭：第 \(step) 次") }
            if steady.withCard >= Self.steadyReadings.withCard || steady.atAll >= Self.steadyReadings.atAll { return true }
        }
        return false
    }

    private func request(_ action: PageRequest.Action, _ position: Double? = nil) throws -> PageReply {
        try page.reply(to: PageRequest(action: action, thread: thread, partner: partner, position: position))
    }
}
