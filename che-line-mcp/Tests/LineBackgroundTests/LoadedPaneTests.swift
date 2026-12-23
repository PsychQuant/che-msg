import Testing
import LineLocalReader
@testable import LineBackgroundKit

struct LoadedPaneTests {
    @Test func onlyUseAContinuousTimedTail() throws {
        let rows = ["未確認, 07:50", "未知欄位", "星期五", "今天", "我, 08:00", "A, 早安, 08:01",
                    "以下為尚未閱讀的訊息", "A, 早安, 08:01"].map { PanelSample(fields: ["cell_value": $0]) }
        let result = try LoadedPane.decode(rows, title: "B")
        #expect(result.title == "B" && result.rows.count == 3)
        #expect(result.rows.first?.minute == 480 && result.rows.last?.minute == 481)
        #expect(result.skipped == 3)
    }

    @Test func unconfirmedLastRowsNeverSilentlySucceed() {
        let items = ["訊息, 09:11", "新內容, 09:12", "新文字, 09:13", "unavailable"].map {
            PanelSample(fields: ["cell_value": $0])
        }
        #expect(throws: ReadFailure("insufficient_overlap")) { try LoadedPane.decode(items, title: nil) }
        #expect(throws: ReadFailure.self) { try LoadedPane.decode([], title: nil) }
    }
}
