import Foundation
import JavaScriptCore
import Testing
@testable import InstagramArchiveCore

/// Runs the plugin's real page script on the made-up page in `fake-page.js`. No browser is involved.
final class FakePage: ConversationPage {
    private let context: JSContext
    private let script: PageScript
    private(set) var requests: [PageRequest] = []
    /// Called before each request with how many `read` requests came before it.
    var before: (FakePage, PageRequest, Int) -> Void = { _, _, _ in }

    static let thread = "100200300"
    static let partner = "example_partner"
    static let pluginDirectory = URL(filePath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    init(_ changes: String = "{}") throws {
        context = try #require(JSContext())
        script = try PageScript(contentsOf: Self.pluginDirectory.appending(path: "scripts/instagram-page.js"))
        let fake = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "fake-page.js")
        context.evaluateScript(try String(contentsOf: fake, encoding: .utf8))
        try set(changes)
    }

    /// `messages` are JavaScript object literals, e.g. `{side: "me", text: "hi"}`.
    convenience init(messages: [String], _ changes: String = "{}") throws {
        try self.init("Object.assign({messages: [\(messages.joined(separator: ","))]}, \(changes))")
    }

    func set(_ changes: String) throws {
        context.evaluateScript("fake.set(\(changes))")
        if let exception = context.exception { throw PageError.unreadable("\(exception)") }
    }

    func answer(to request: PageRequest) throws -> String {
        before(self, request, requests.count { $0.action == .read })
        requests.append(request)
        context.evaluateScript("fake.refresh()")
        let value = context.evaluateScript(try script.expression(for: request))
        if let exception = context.exception { throw PageError.unreadable("\(exception)") }
        return try #require(value?.toString())
    }

    var scrollTop: Double { context.evaluateScript("fake.scrollTop()").toDouble() }
    func move(by distance: Double) { context.evaluateScript("fake.moveBy(\(distance))") }
    /// How often something inside the message area was read since `forget()`.
    var touched: Int { Int(context.evaluateScript("fake.touched()").toInt32()) }
    func forget() { context.evaluateScript("fake.forget()") }

    func request(_ action: PageRequest.Action, _ position: Double? = nil) -> PageRequest {
        PageRequest(action: action, thread: Self.thread, partner: Self.partner, position: position)
    }

    /// What one screen gives without scrolling.
    func read() throws -> PageReply { try reply(to: request(.read)) }
}

enum Sample {
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 8 * 3600)!
        return calendar
    }()

    /// Sunday 2026-12-27 10:30 +08:00
    static let now = calendar.date(from: DateComponents(year: 2026, month: 12, day: 27, hour: 10, minute: 30))!

    /// `count` messages by turns, every tenth preceded by a time marker, with heights that differ.
    static func conversation(_ count: Int) -> [String] {
        (1...count).flatMap { number -> [String] in
            let message = #"{side: "\#(number % 3 == 0 ? "me" : "them")", text: "message \#(number).", height: \#(40 + number % 5 * 20)}"#
            guard number % 10 == 1 else { return [message] }
            let day = number / 10 + 1
            return [#"{side: "time", text: "2025年3月\#(day)日 下午1:0\#(day % 10)", height: 30}"#, message]
        }
    }

    static func reader(_ page: FakePage) -> ConversationReader {
        ConversationReader(page: page, thread: FakePage.thread, partner: FakePage.partner, pause: {}, progress: { _ in })
    }

    static func capture(_ page: FakePage) throws -> Capture { try reader(page).read() }

    static func archive(_ page: FakePage) throws -> ConversationArchive { archive(try capture(page)) }

    static func archive(_ capture: Capture) -> ConversationArchive {
        ConversationArchive(capture: capture, partner: FakePage.partner, capturedAt: now, calendar: calendar)
    }
}

/// One run of the command on a made-up page.
final class CommandRun {
    static let url = "https://www.instagram.com/direct/t/100200300/"
    private(set) var printed = ""
    private(set) var errors = ""
    private(set) var code: Int32 = -1

    init(_ arguments: [String], on page: any ConversationPage) {
        let command = ArchiveCommand(
            openPage: { _, _ in page }, pause: {}, now: { Sample.now }, calendar: Sample.calendar,
            output: { self.printed += $0 + "\n" }, errorOutput: { self.errors += $0 + "\n" })
        code = command.run(arguments)
    }

    static func archive(_ page: any ConversationPage, into directory: String) -> CommandRun {
        CommandRun(
            ["archive", "--profile", "Work", "--url", url, "--partner", FakePage.partner, "--output", directory], on: page)
    }
}

/// A directory of its own for one test, removed afterwards.
final class ScratchDirectory {
    let url: URL

    init() throws {
        let made = FileManager.default.temporaryDirectory.appending(path: "instagram-archive-test-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        url = made.resolvingSymlinksInPath()
    }

    deinit { try? FileManager.default.removeItem(at: url) }

    /// Every file and directory below it that carries the name of an archive.
    func archives() throws -> [String] {
        try FileManager.default.subpathsOfDirectory(atPath: url.path)
            .filter { ($0 as NSString).lastPathComponent.contains(FakePage.partner) }
    }

    func directory(_ path: String) throws -> URL {
        let made = url.appending(path: path, directoryHint: .isDirectory)
        try FileManager.default.createDirectory(at: made, withIntermediateDirectories: true)
        return made
    }
}
