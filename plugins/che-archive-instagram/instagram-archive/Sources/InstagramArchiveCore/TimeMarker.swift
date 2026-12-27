import Foundation

/// A time Instagram puts between messages. Only the forms listed in the specification are known; they are
/// the ones of the interface in Traditional Chinese.
struct TimeMarker: Equatable {
    let date: Date
    /// `yyyy-MM-dd HH:mm`
    let heading: String

    private static let weekdays = ["日": 1, "天": 1, "一": 2, "二": 3, "三": 4, "四": 5, "五": 6, "六": 7]

    /// nil when `text` is not a time marker. A day without a date is counted back from `capturedAt`.
    static func parse(_ text: String, capturedAt: Date, calendar: Calendar) -> TimeMarker? {
        let plain = text.precomposedStringWithCompatibilityMapping.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let match = plain.wholeMatch(of: /(?:(.+?)\s+)?(上午|下午)\s*(\d{1,2}):(\d{2})/),
              let hour = Int(match.3), (1...12).contains(hour), let minute = Int(match.4), minute < 60,
              var parts = day(match.1.map(String.init), capturedAt: capturedAt, calendar: calendar)
        else { return nil }
        parts.hour = hour % 12 + (match.2 == "下午" ? 12 : 0)
        parts.minute = minute
        guard parts.isValidDate(in: calendar), let date = calendar.date(from: parts),
              let year = parts.year, let month = parts.month, let day = parts.day else { return nil }
        return TimeMarker(date: date, heading: String(
            format: "%04d-%02d-%02d %02d:%02d", year, month, day, parts.hour ?? 0, minute))
    }

    private static func day(_ text: String?, capturedAt: Date, calendar: Calendar) -> DateComponents? {
        func daysBefore(_ days: Int) -> DateComponents? {
            calendar.date(byAdding: .day, value: -days, to: capturedAt)
                .map { calendar.dateComponents([.year, .month, .day], from: $0) }
        }
        guard let text, text != "今天" else { return daysBefore(0) }
        if text == "昨天" { return daysBefore(1) }
        if let match = text.wholeMatch(of: /(?:週|星期)([日天一二三四五六])/), let weekday = weekdays[String(match.1)] {
            let days = (calendar.component(.weekday, from: capturedAt) - weekday + 7) % 7
            return daysBefore(days == 0 ? 7 : days)
        }
        let numbers = text.wholeMatch(of: /(\d{4})\/(\d{1,2})\/(\d{1,2})/)?.output
            ?? text.wholeMatch(of: /(\d{4})年(\d{1,2})月(\d{1,2})日/)?.output
        guard let numbers else { return nil }
        return DateComponents(year: Int(numbers.1), month: Int(numbers.2), day: Int(numbers.3))
    }
}
