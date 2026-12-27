import Testing
@testable import InstagramArchiveCore

@Suite struct TimeMarkerTests {
    // spectra-scenario: instagram-archive / A conversation is written / time markers
    @Test(arguments: [
        ("2025/7/29 上午10:44", "2025-07-29 10:44"),
        ("2026年1月14日 下午11:11", "2026-01-14 23:11"),
        ("週日 下午11:30", "2026-12-20 23:30"),
        ("星期六 上午12:05", "2026-12-26 00:05"),
        ("昨天 下午12:05", "2026-12-26 12:05"),
        ("今天 上午9:05", "2026-12-27 09:05"),
        ("上午9:05", "2026-12-27 09:05"),
        ("2025年13月1日 上午9:05", nil),
        ("2025/7/29 下午13:05", nil),
        ("see you 上午9:05", nil),
        ("", nil),
    ])
    func `Known forms become a date`(text: String, heading: String?) {
        #expect(TimeMarker.parse(text, capturedAt: Sample.now, calendar: Sample.calendar)?.heading == heading)
    }
}
