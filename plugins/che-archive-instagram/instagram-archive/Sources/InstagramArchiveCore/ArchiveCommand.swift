import Foundation

/// The command line. Prints no text of a message.
struct ArchiveCommand {
    var openPage: (_ profile: String, _ thread: String) throws -> any ConversationPage
    var pause: () -> Void
    var now: () -> Date
    var calendar: Calendar
    var output: (String) -> Void
    var errorOutput: (String) -> Void

    enum ExitCode { static let complete: Int32 = 0, failure: Int32 = 1, usage: Int32 = 2, incomplete: Int32 = 3 }

    private struct Usage: Error { let reason: String }

    private static let usage = """
        用法：
          instagram-archive partner --profile <Safari profile> --url <對話網址>
              印出這段對話的對象，不讀訊息。
          instagram-archive archive --profile <Safari profile> --url <對話網址> --partner <帳號> --output <絕對路徑的目錄>
              讀整段對話，寫成一份 Markdown。
        結束碼：0 完整，3 不完整，1 失敗、沒有輸出，2 指令寫錯。
        """

    func run(_ arguments: [String]) -> Int32 {
        do {
            switch arguments.first {
            case "partner":
                let options = try Self.options(arguments.dropFirst(), names: ["--profile", "--url"])
                return try printPartner(options)
            case "archive":
                let options = try Self.options(arguments.dropFirst(), names: ["--profile", "--url", "--partner", "--output"])
                return try archive(options)
            case "help", "--help":
                output(Self.usage)
                return ExitCode.complete
            default:
                throw Usage(reason: "要指定 partner 或 archive。")
            }
        } catch let error as Usage {
            errorOutput("Error: \(error.reason)\n\(Self.usage)")
            return ExitCode.usage
        } catch {
            errorOutput("Error: \(error)")
            return ExitCode.failure
        }
    }

    private func printPartner(_ options: [String: String]) throws -> Int32 {
        let thread = try Self.thread(options)
        let page = try openPage(options["--profile"]!, thread)
        output("對話的對象：\(try page.reply(to: PageRequest(action: .state, thread: thread)).partner)")
        return ExitCode.complete
    }

    private func archive(_ options: [String: String]) throws -> Int32 {
        let thread = try Self.thread(options)
        let partner = options["--partner"]!
        let directory = options["--output"]!
        guard partner.wholeMatch(of: /[A-Za-z0-9._]{1,30}/) != nil else { throw Usage(reason: "--partner 不是 Instagram 帳號。") }
        guard directory.hasPrefix("/") else { throw Usage(reason: "--output 要是絕對路徑。") }

        let start = now()
        let name = "\(partner)-\(Self.stamp(start, calendar))"
        let names = (complete: "\(name).md", incomplete: "\(name)-incomplete.md")
        try OutputLocation.check(directory: directory, fileNames: [names.complete, names.incomplete])

        let page = try openPage(options["--profile"]!, thread)
        let capture = try ConversationReader(
            page: page, thread: thread, partner: partner, pause: pause, progress: errorOutput).read()
        let result = ConversationArchive(capture: capture, partner: partner, capturedAt: start, calendar: calendar)
        let file = result.isComplete ? names.complete : names.incomplete
        try OutputLocation.write(result.markdown, to: file, in: directory)

        output("狀態：\(result.state)")
        result.problems.forEach { output("  - \($0)") }
        output("內容：\(ConversationArchive.counts(result.items))，共讀 \(capture.sections.count) 段")
        output("檔案：\(directory)/\(file)")
        return result.isComplete ? ExitCode.complete : ExitCode.incomplete
    }

    /// Every name once, each with a value that is not empty.
    private static func options(_ arguments: ArraySlice<String>, names: [String]) throws -> [String: String] {
        var options: [String: String] = [:]
        var rest = arguments
        while let name = rest.popFirst() {
            guard names.contains(name), options[name] == nil else { throw Usage(reason: "不認得或重複的參數 \(name)。") }
            guard let value = rest.popFirst(), !value.isEmpty, !value.hasPrefix("--") else { throw Usage(reason: "\(name) 沒有值。") }
            options[name] = value
        }
        if let missing = names.first(where: { options[$0] == nil }) { throw Usage(reason: "缺少 \(missing)。") }
        return options
    }

    private static func thread(_ options: [String: String]) throws -> String {
        guard let match = options["--url"]!.wholeMatch(of: /(?:https:\/\/)?(?:www\.)?instagram\.com\/direct\/t\/(\d+)\/?/)
        else { throw Usage(reason: "--url 要是一段對話的網址：https://www.instagram.com/direct/t/<數字>/。") }
        return String(match.1)
    }

    private static func stamp(_ date: Date, _ calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day, .hour, .minute, .second], from: date)
        return String(
            format: "%04d%02d%02d-%02d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0,
            parts.hour ?? 0, parts.minute ?? 0, parts.second ?? 0)
    }
}

/// Runs the command with Safari and gives its exit code.
public func runInstagramArchive(_ arguments: [String], environment: [String: String]) -> Int32 {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = .current
    return ArchiveCommand(
        openPage: { profile, thread in
            guard let executable = SafariPage.executable(in: environment["PATH"] ?? "") else {
                throw PageError.safariBrowser("PATH 裡找不到 safari-browser，請先安裝它。")
            }
            guard let script = environment["INSTAGRAM_ARCHIVE_PAGE_SCRIPT"] else {
                throw PageError.unreadable("沒有頁面腳本。請用 scripts/instagram-archive.sh 執行。")
            }
            return SafariPage(
                executable: executable, profile: profile, thread: thread,
                script: try PageScript(contentsOf: URL(filePath: script)))
        },
        pause: { Thread.sleep(forTimeInterval: ConversationReader.waitingTime()) },
        now: { Date() },
        calendar: calendar,
        output: { print($0) },
        errorOutput: { FileHandle.standardError.write(Data(($0 + "\n").utf8)) }
    ).run(arguments)
}
