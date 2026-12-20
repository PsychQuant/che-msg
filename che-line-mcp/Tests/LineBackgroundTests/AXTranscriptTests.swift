import Foundation
import Testing
import LineLocalReader
@testable import LineBackgroundKit

struct AXTranscriptTests {
    private func field(_ text: String) -> PanelSample { PanelSample(fields: ["cell_value": text]) }
    @Test func nativeClockAndFieldBoundaries() {
        #expect(TranscriptLine.parse(field("2026.12.16 星期三")) == .date)
        #expect(TranscriptLine.parse(field("阿 光, 午安, 下午12:01")) == .message(BackgroundRow("阿 光, 午安", minute: 721, commaDelimited: true)))
        #expect(TranscriptLine.parse(field("阿 光, 說, 明天\n再會, 下午 1:02")) == .message(BackgroundRow("阿 光, 說, 明天\n再會", minute: 782, commaDelimited: true)))
        #expect(TranscriptLine.parse(field("我到家了, 上午12:03, 已讀")) == .message(BackgroundRow("我到家了", minute: 3)))
        #expect(TranscriptLine.parse(field("阿 光, 文字, 下午13:55")) == .boundary)
        #expect(TranscriptLine.parse(field("沒有時間的訊息")) == .boundary)
        #expect(TranscriptLine.parse(PanelSample(fields: [:], unavailable: true)) == .boundary)
    }

    @Test func aStandaloneUnreadDividerIsNotAMissingMessage() {
        let history = [BackgroundRow("甲 一二三四", minute: 600), BackgroundRow("乙 準時", minute: 601),
                       BackgroundRow("乙 沒問題", minute: 602)]
        let sample = [field("今天"), field("甲, 一二三四, 上午10:00"), field("乙, 準時, 上午10:01"),
                      field("乙, 沒問題, 上午10:02"), field("以下為尚未閱讀的訊息"),
                      field("乙, 未讀訊息, 上午10:03")]
        let counts = ComparisonCounts(samples: sample, history: history)
        #expect(counts.banners == 1 && counts.unknown == 0)
        #expect(counts.longestRun == 3 && counts.timedBeforeEnd == 3 && counts.minuteConflicts == 0)
        #expect(counts.trailingUnknown == 0 && counts.trailingKnown == 1)
        #expect(TranscriptLine.parse(sample.last!) == .message(BackgroundRow("乙, 未讀訊息", minute: 603, commaDelimited: true)))
    }

    @Test func positionCountsRequireContiguousTailEvidence() {
        let history = [BackgroundRow("甲 私人訊息甲", minute: 601), BackgroundRow("乙 第二筆", minute: 602),
                       BackgroundRow("甲 第三筆", minute: 603)]
        let sample = [field("今天"), field("甲, 私人訊息甲, 上午 10:01"), field("乙, 第二筆, 上午10:02"),
                      field("甲, 第三筆, 上午10:03"), field("乙, 新資料, 上午10:04"),
                      PanelSample(fields: [:], unavailable: true)]
        let counts = ComparisonCounts(samples: sample, history: history)
        #expect(counts.aligned == 3 && counts.competing == 0)
        #expect(counts.referenceEndMatches == 1 && counts.consecutiveAtEnd == 3)
        #expect(counts.trailingKnown == 1 && counts.trailingUnknown == 1)
        #expect(counts.missingReferenceEnd == 0)
        let before = ComparisonCounts(samples: Array(sample.prefix(3)), history: history)
        #expect(before.referenceEndMatches == 0 && before.missingReferenceEnd == 1)
    }

    @Test func noPrivatePayloadInComparison() throws {
        let samples = [field("2026.12.16 星期三"), field("阿 光, 午安, 下午12:01"),
                       field("無法辨識"), field("我到家了, 上午12:03, 已讀")]
        let history = [BackgroundRow("阿 光 午安", minute: 721), BackgroundRow("我 我到家了", minute: 3)]
        let counts = ComparisonCounts(samples: samples, history: history)
        #expect(counts.timed == 2 && counts.unknown == 1 && counts.separators == 1)
        #expect(counts.exact == 1 && counts.suffixOnly == 1 && counts.cleanTail == 1)
        let text = String(decoding: try lineJSON(counts), as: UTF8.self)
        for privateValue in ["阿 光", "午安", "我到家了", "12:01", "2026"] {
            #expect(!text.contains(privateValue))
        }
    }
}
