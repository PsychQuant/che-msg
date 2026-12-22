import XCTest

/// The date code must not read the host's calendar (PsychQuant/che-msg#84, #121). On a Gregorian
/// host a formatter or a day calculation that does still gives the right dates, so no test of its
/// results fails there; this one reads the package's sources instead.
///
/// It reports these, outside comments, and nothing else:
/// - `Calendar.current`, `Calendar.autoupdatingCurrent`, `NSCalendar.current` and
///   `NSCalendar.autoupdatingCurrent`, also written `calendar = .current` or `: Calendar = .current`
/// - `Locale.current.calendar` and `Locale.autoupdatingCurrent.calendar`, which are the same calendar
/// - a `DateFormatter()` that is not `let <name> = DateFormatter()` followed, in the same block, by
///   `<name>.locale = Locale(identifier: "en_US_POSIX")` as the only value given to its locale.
///   That locale fixes both the calendar and the digits, so a formatter needs no calendar of its own.
///
/// `TimeZone.current` is allowed: days are read in the server's zone on purpose.
final class HostCalendarSourceTests: XCTestCase {
    func testNoSourceFileReadsTheHostCalendar() throws {
        let sources = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("Sources")
        let files = try XCTUnwrap(FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil))
            .compactMap { $0 as? URL }.filter { $0.pathExtension == "swift" }
        XCTAssertTrue(files.contains { $0.lastPathComponent == "DateParsing.swift" }, "the sources were not found")
        var formatters = 0
        for file in files {
            let source = try String(contentsOf: file, encoding: .utf8)
            formatters += codeLines(source).filter { matches($0, Self.newFormatter) }.count
            for use in hostCalendarUses(source) { XCTFail("\(file.lastPathComponent):\(use)") }
        }
        XCTAssertGreaterThan(formatters, 0, "no DateFormatter() was recognised, so none was checked")
    }

    /// The check itself, on what it must report and what it must let through.
    func testTheCheckReportsEachUseOfTheHostCalendar() {
        for bad in ["let day = Calendar.current.startOfDay(for: date)",
                    "var calendar = Calendar.autoupdatingCurrent",
                    "let c = NSCalendar.current",
                    "f.calendar = .current",
                    "let c: Calendar = .autoupdatingCurrent",
                    "var calendar = Locale.current.calendar",
                    "let c = Locale.autoupdatingCurrent.calendar",
                    "let f = DateFormatter()\nf.dateFormat = \"yyyy-MM-dd\"",
                    "let f = DateFormatter()\nf.locale = Locale.current",
                    "let f = DateFormatter()\nf.locale = Locale(identifier: \"en_US_POSIX\")\nf.locale = .current",
                    "let f = DateFormatter()\n// f.locale = Locale(identifier: \"en_US_POSIX\")",
                    "func a() {\n    let f = DateFormatter()\n}\nfunc b() {\n    f.locale = Locale(identifier: \"en_US_POSIX\")\n}",
                    "let f = DateFormatter()\nlet g = DateFormatter()\ng.locale = Locale(identifier: \"en_US_POSIX\")",
                    "return DateFormatter().string(from: date)",
                    "let f: DateFormatter = .init()"] {
            XCTAssertEqual(hostCalendarUses(bad).count, 1, bad)
        }
        for good in ["var calendar = Calendar(identifier: .gregorian)\ncalendar.timeZone = .current",
                     "// never Calendar.current",
                     "let day = noon // not Calendar.current",
                     "let f = DateFormatter()\nf.dateFormat = \"HH:mm\"\nf.locale = Locale(identifier: \"en_US_POSIX\")",
                     "let f = ISO8601DateFormatter()",
                     "code = Locale.current.language.languageCode?.identifier ?? \"en\"",
                     "private static func make() -> DateFormatter {"] {
            XCTAssertEqual(hostCalendarUses(good), [], good)
        }
    }

    // MARK: - The check

    private static let newFormatter = #"\bDateFormatter(\.init)?\(\)|:\s*DateFormatter\s*=\s*\.init\(\)"#
    private static let hostCalendar = #"\b(NS)?Calendar\.(current|autoupdatingCurrent)\b|\bLocale\.(current|autoupdatingCurrent)\.calendar\b|\b[Cc]alendar\s*[:=]\s*\.(current|autoupdatingCurrent)\b"#

    private func matches(_ line: String, _ pattern: String) -> Bool {
        line.range(of: pattern, options: .regularExpression) != nil
    }

    /// The lines without their comments, so that a comment may name what the code must not use.
    private func codeLines(_ source: String) -> [String] {
        source.components(separatedBy: "\n").map { line in
            guard let comment = line.range(of: #"(^|\s)//.*$"#, options: .regularExpression) else { return line }
            return String(line[..<comment.lowerBound])
        }
    }

    /// `<line number>: <what is wrong>` for each use of the host's calendar in `source`.
    private func hostCalendarUses(_ source: String) -> [String] {
        let lines = codeLines(source)
        return lines.indices.compactMap { index in
            if matches(lines[index], Self.hostCalendar) {
                return "\(index + 1): uses the host's calendar; use Calendar(identifier: .gregorian)"
            }
            if matches(lines[index], Self.newFormatter), !setsThePOSIXLocale(lines, from: index) {
                return "\(index + 1): a DateFormatter without the en_US_POSIX locale follows the host's Region"
            }
            return nil
        }
    }

    /// Whether the formatter made on line `index` is given the `en_US_POSIX` locale, and no other,
    /// before its block ends.
    private func setsThePOSIXLocale(_ lines: [String], from index: Int) -> Bool {
        guard let name = lines[index].range(of: #"(?<=\b(let|var) )\w+(?= = DateFormatter\(\)\s*$)"#, options: .regularExpression)
            .map({ String(lines[index][$0]) }) else { return false }
        func indent(_ line: String) -> Int { line.prefix { $0 == " " }.count }
        let block = lines[(index + 1)...].prefix { $0.allSatisfy(\.isWhitespace) || indent($0) >= indent(lines[index]) }
        let locales = block.map { $0.trimmingCharacters(in: .whitespaces) }.filter { $0.hasPrefix("\(name).locale") }
        return !locales.isEmpty && locales.allSatisfy { $0 == "\(name).locale = Locale(identifier: \"en_US_POSIX\")" }
    }
}
