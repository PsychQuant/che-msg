import Darwin
import Foundation
import Testing
@testable import LineLocalReader

struct LoadedLibraryTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let initial = [
        BackgroundRow("測試第一筆資料", minute: 480),
        BackgroundRow("測試第二筆資料", minute: 481),
        BackgroundRow("測試第三筆資料", minute: 482)
    ]
    let extra = BackgroundRow("重複的內容也要保留", minute: 483)
    let raw = Data("2026.12.14 星期一\n08:00 測試第一筆資料\n08:01 測試第二筆資料\n08:02 測試第三筆資料\n".utf8)

    // spectra-scenario: line-ax-export / Save the first loaded portion
    @Test func firstSnapshotIsPrivateAndShowsObservedTimes() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            #expect(throws: ReadFailure("export_missing")) { try library.snapshot() }
            let saved = try library.update(at: start, read: { LoadedTranscript(initial, skipped: 1, title: "B") })
            #expect(saved.status == "created" && saved.added == 3 && saved.skipped == 1)
            let account = try library.snapshot()
            let chat = try #require(account.chats.first)
            #expect(chat.title == "B" && chat.messages.count == 3)
            let observedOnly = chat.messages.allSatisfy { $0.observationOnly }
            #expect(observedOnly)
            let page = try QuerySession().read(Query(.history, chatID: chat.chatID), from: [account])
            let reply = try #require(try JSONSerialization.jsonObject(with: lineJSON(page)) as? [String:Any])
            #expect(reply["partial"] as? Bool == true)
            #expect(reply["source"] as? String == "line-background")
            let items = try #require(reply["items"] as? [[String:Any]])
            #expect(items.first?["sent_at"] is NSNull && items.first?["observed_at"] != nil)
            var info = stat()
            #expect(lstat(root.appendingPathComponent(LoadedLibrary.journalName).path, &info) == 0)
            #expect(info.st_mode & 0o777 == 0o600)
            let repeated = try library.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            #expect(repeated.status == "current" && repeated.added == 0)
        }
    }

    // spectra-scenario: line-ax-export / Append a unique overlap
    @Test func onlyAppendTheVerifiedSuffixLeavingOriginalAlone() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("random.txt")
            try raw.write(to: file)
            let library = LoadedLibrary(root: root)
            let before = try library.snapshot()
            let sample = LoadedTranscript(initial + [extra, extra], title: "B")
            let saved = try library.update(at: start, read: { sample })
            #expect(saved.status == "updated" && saved.added == 2 && saved.matched == 3)
            let after = try library.snapshot()
            #expect(before.revision != after.revision)
            #expect(before.chats.first?.chatID == after.chats.first?.chatID)
            #expect(after.chats.first?.messages.count == 5)
            #expect(after.chats.first?.messages.filter(\.observationOnly).count == 2)
            #expect(try Data(contentsOf: file) == raw)
            let repeated = try library.update(at: start, read: { sample })
            #expect(repeated.added == 0)
            try Data("2026.12.14 星期一\n08:00 其他\n".utf8).write(to: file)
            #expect(throws: ReadFailure("source_changed")) { try library.snapshot() }
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A fragment stored as AD
    @Test func fragmentStoredAsTheAdvertisementLabelTakesTheRealName() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "AD") })
            let saved = try library.update(at: start, read: { LoadedTranscript(initial + [extra], title: "讀書會") })
            #expect(saved.status == "updated" && saved.added == 1 && saved.matched == 3)
            let chats = try library.snapshot().chats
            #expect(chats.map(\.title) == ["讀書會"])
            #expect(chats.first?.messages.count == 4)
            // A capture without a name keeps the one stored.
            let unnamed = try library.update(at: start, read: { LoadedTranscript(initial + [extra, extra]) })
            #expect(unnamed.status == "updated" && unnamed.added == 1)
            #expect(try library.snapshot().chats.map(\.title) == ["讀書會"])
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A verified capture without news
    @Test func verifiedCaptureWithoutNewMessagesNamesTheFragment() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "AD") })
            let saved = try library.update(at: start, read: { LoadedTranscript(initial, title: "讀書會") })
            #expect(saved.status == "current" && saved.added == 0 && saved.matched == 3)
            let chat = try #require(try library.snapshot().chats.first)
            #expect(chat.title == "讀書會" && chat.messages.count == 3)
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A named chat comes first
    @Test func namedChatIsPreferredOverAFragmentStoredAsAD() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let rows = (0..<20).map { BackgroundRow("合成訊息第\($0)筆", minute: 480 + $0) }
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[0..<5]), title: "AD") })
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[8..<13]), title: "讀書會") })
            let saved = try library.update(at: start, read: { LoadedTranscript(rows, title: "讀書會") })
            #expect(saved.status == "updated" && saved.added == 7)
            #expect(try library.snapshot().chats.map(\.title).sorted { ($0 ?? "") < ($1 ?? "") } == ["AD", "讀書會"])
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A capture without a name
    @Test func captureWithoutANameDoesNotChooseTheNamedChat() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let rows = (0..<20).map { BackgroundRow("合成訊息第\($0)筆", minute: 480 + $0) }
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[0..<5]), title: "AD") })
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[8..<13]), title: "讀書會") })
            #expect(throws: ReadFailure("ambiguous_overlap")) {
                try library.update(at: start, read: { LoadedTranscript(rows, title: nil) })
            }
            #expect(try library.snapshot().chats.map(\.messages.count).sorted() == [5, 5])
        }
    }

    // spectra-scenario: line-ax-export / Reject a gap or ambiguity
    @Test func neverGuessTheAccountOrCommitOnViewChange() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let input = LoadedTranscript(initial + [extra])
            try raw.write(to: root.appendingPathComponent("a.txt"))
            #expect(throws: ReadFailure("view_changed")) {
                try library.update(at: start, read: { input }, validate: { throw ReadFailure("view_changed") })
            }
            #expect(throws: ReadFailure("insufficient_overlap")) {
                try library.update(at: start, read: { LoadedTranscript([extra]) })
            }
            try raw.write(to: root.appendingPathComponent("b.txt"))
            #expect(throws: ReadFailure("ambiguous_overlap")) { try library.update(at: start, read: { input }) }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(LoadedLibrary.journalName).path))
        }
    }

    @Test func olderLoadedRowsDoNotDisguiseTheVerifiedTail() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            let visible = [BackgroundRow("前一天已經存在的訊息", minute: 470)] + initial + [extra]
            let updated = try library.update(at: start, read: { LoadedTranscript(visible, title: "B") })
            #expect(updated.added == 1 && updated.matched == 3)
            let saved = try library.snapshot()
            #expect(saved.chats.first?.messages.count == 4)
        }
    }

    @Test func repeatedAnchorInLongerVisibleWindowMustNotBeGuessed() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            let visible = [extra] + initial + [extra] + initial + [extra]
            #expect(throws: ReadFailure("ambiguous_overlap")) {
                try library.update(at: start, read: { LoadedTranscript(visible, title: "B") })
            }
            #expect(try library.snapshot().chats.first?.messages.count == 3)
        }
    }

    @Test func keepCommasInOutgoingMessagesAndRejectChangedFiles() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let visible = LoadedTranscript([
                BackgroundRow("Hello, everyone", minute: 480),
                BackgroundRow("Hello, again", minute: 481),
                BackgroundRow("See you, tomorrow", minute: 482)
            ], title: "A")
            _ = try library.update(at: start, read: { visible })
            let repeatCall = try library.update(at: start, read: { visible })
            #expect(repeatCall.status == "current")
            let file = root.appendingPathComponent(LoadedLibrary.journalName)
            let original = try Data(contentsOf: file)
            #expect(throws: ReadFailure("source_changed")) {
                try library.update(at: start, read: {
                    try self.raw.write(to: root.appendingPathComponent("added.txt"))
                    return LoadedTranscript(visible.rows + [self.extra], title: "A")
                })
            }
            #expect(try Data(contentsOf: file) == original)
        }
    }

    @Test func separateChatsCannotContaminateOneAnotherAndGapsAreExplicit() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            for name in ["A", "B"] {
                let result = try library.update(at: start, read: { LoadedTranscript(initial, title: name) })
                #expect(result.status == "created")
            }
            let other = [extra, extra, extra]
            #expect(throws: ReadFailure("history_gap")) {
                try library.update(at: start, read: { LoadedTranscript(other, title: "B") })
            }
            #expect(try library.snapshot().chats.count == 2)
        }
    }

    private func later(_ rows: [BackgroundRow], by minutes: Int) -> [BackgroundRow] {
        rows.map { BackgroundRow($0.text, minute: (($0.minute ?? 0) + minutes) % 1440) }
    }

    private func firstItem(_ library: LoadedLibrary) throws -> [String: Any] {
        let account = try library.snapshot()
        let page = try QuerySession().read(Query(.history, chatID: account.chats[0].chatID), from: [account])
        let reply = try #require(try JSONSerialization.jsonObject(with: lineJSON(page)) as? [String: Any])
        return try #require((reply["items"] as? [[String: Any]])?.first)
    }

    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone
    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone / One hour later
    @Test func storedRowsContinueInAnotherTimeZoneAndBack() throws {
        try withScratch { root in
            let home = LoadedLibrary(root: root, zone: taipei)
            let away = LoadedLibrary(root: root, zone: tokyo)
            _ = try home.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            let old = try firstItem(away)
            #expect(old["displayed_time"] as? String == "08:02")
            #expect(old["displayed_timezone"] as? String == "Asia/Taipei")

            let visible = later(initial + [extra], by: 60)
            let saved = try away.update(at: start, read: { LoadedTranscript(visible, title: "B") })
            #expect(saved.status == "updated" && saved.matched == 3 && saved.added == 1)
            let new = try firstItem(away)
            #expect(new["displayed_time"] as? String == "09:03")
            #expect(new["displayed_timezone"] as? String == "Asia/Tokyo")
            let again = try away.update(at: start, read: { LoadedTranscript(visible, title: "B") })
            #expect(again.status == "current")
            let back = try home.update(at: start, read: { LoadedTranscript(initial + [extra], title: "B") })
            #expect(back.status == "current" && back.matched == 4)
        }
    }

    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone / Past midnight
    @Test func conversionWrapsPastMidnightAndNeverJoinsUnconvertedRows() throws {
        try withScratch { root in
            let evening = later(initial, by: 940)   // 23:40 to 23:42
            _ = try LoadedLibrary(root: root, zone: taipei)
                .update(at: start, read: { LoadedTranscript(evening, title: "B") })
            let away = LoadedLibrary(root: root, zone: tokyo)
            #expect(throws: ReadFailure("history_gap")) {
                try away.update(at: start, read: { LoadedTranscript(evening + [extra], title: "B") })
            }
            let next = BackgroundRow("過了午夜的新訊息", minute: 43)
            let saved = try away.update(at: start, read: { LoadedTranscript(later(evening, by: 60) + [next], title: "B") })
            #expect(saved.matched == 3 && saved.added == 1)
            // A winter observation: New York is 13 hours behind Taipei.
            let far = LoadedLibrary(root: root, zone: TimeZone(identifier: "America/New_York")!)
            let same = later(evening, by: 1440 - 13 * 60) + later([next], by: 1440 - 14 * 60)
            #expect(try far.update(at: start, read: { LoadedTranscript(same, title: "B") }).status == "current")
        }
    }

    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone / A matched export keeps its time zone
    @Test func matchedExportKeepsTheTimeZoneItWasMatchedIn() throws {
        try withScratch { root in
            try raw.write(to: root.appendingPathComponent("random.txt"))
            let home = LoadedLibrary(root: root, zone: taipei)
            _ = try home.update(at: start, read: { LoadedTranscript(initial + [extra], title: "B") })
            func sent(_ library: LoadedLibrary) throws -> [Date] {
                try library.snapshot().chats[0].messages.filter { !$0.observationOnly }.map(\.sentAt)
            }
            let away = LoadedLibrary(root: root, zone: tokyo)
            #expect(try sent(away) == sent(home))
            let next = BackgroundRow("換時區之後的新訊息", minute: 544)
            let visible = later(initial + [extra], by: 60) + [next]
            let saved = try away.update(at: start, read: { LoadedTranscript(visible, title: "B") })
            #expect(saved.matched == 4 && saved.added == 1)
            #expect(try home.snapshot().chats.count == 1)
        }
    }

    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone / Two exports matched in two zones
    @Test func exportFirstMatchedAwayFromHomeKeepsThatTimeZone() throws {
        try withScratch { root in
            let home = LoadedLibrary(root: root, zone: taipei)
            _ = try home.update(at: start, read: { LoadedTranscript([extra, extra, initial[0]], title: "A") })
            try raw.write(to: root.appendingPathComponent("saved-in-tokyo.txt"))
            let away = LoadedLibrary(root: root, zone: tokyo)
            let saved = try away.update(at: start, read: { LoadedTranscript(initial + [extra], title: "B") })
            #expect(saved.status == "updated" && saved.matched == 3)
            let times = try home.snapshot().chats.flatMap(\.messages).filter { !$0.observationOnly }.map(\.sentAt)
            // 08:02 in Tokyo is 07:02 in Taipei.
            #expect(times.first == ISO8601DateFormatter().date(from: "2026-12-14T08:02:00+09:00"))
        }
    }

    @Test func oldReadersKeepWorkingUntilTwoTimeZonesAreStored() throws {
        try withScratch { root in
            let file = root.appendingPathComponent(LoadedLibrary.journalName)
            func stored() throws -> [String: Any] {
                try #require(JSONSerialization.jsonObject(with: Data(contentsOf: file)) as? [String: Any])
            }
            let home = LoadedLibrary(root: root, zone: taipei)
            _ = try home.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            #expect(try stored()["schema"] as? Int == 1)
            _ = try LoadedLibrary(root: root, zone: tokyo)
                .update(at: start, read: { LoadedTranscript(later(initial + [extra], by: 60), title: "B") })
            // A reader that knows one zone per file has to refuse this one.
            #expect(try stored()["schema"] as? Int == 2 && stored()["zone"] as? String == "Asia/Taipei")
            var broken = try stored()
            broken["zone"] = "Nowhere/Unknown"
            try JSONSerialization.data(withJSONObject: broken).write(to: file)
            #expect(throws: ReadFailure("invalid_journal")) { try home.snapshot() }
        }
    }

    /// A time zone that a test changes while a call is running.
    private final class Clock: @unchecked Sendable {
        var zone: TimeZone
        init(_ zone: TimeZone) { self.zone = zone }
    }

    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone / A match without new rows
    @Test func aMatchWithoutNewRowsAlsoKeepsTheTimeZoneOfTheExport() throws {
        try withScratch { root in
            try raw.write(to: root.appendingPathComponent("random.txt"))
            let home = LoadedLibrary(root: root, zone: taipei)
            let first = try home.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            #expect(first.status == "current" && first.matched == 3)
            #expect(try home.snapshot().origin.source == "line-export")
            let away = LoadedLibrary(root: root, zone: tokyo)
            let visible = LoadedTranscript(later(initial + [extra], by: 60), title: "B")
            let saved = try away.update(at: start, read: { visible })
            #expect(saved.status == "updated" && saved.matched == 3 && saved.added == 1)
            #expect(try home.snapshot().chats.count == 1)
        }
    }

    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone / A time that the new zone skips
    @Test func aTimeThatTheNewZoneSkipsDoesNotCloseTheLibrary() throws {
        try withScratch { root in
            let home = LoadedLibrary(root: root, zone: taipei)
            _ = try home.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            try Data("2026.03.08 星期日\n02:30 美國這一天沒有這個時刻\n".utf8).write(to: root.appendingPathComponent("gap.txt"))
            let far = LoadedLibrary(root: root, zone: TimeZone(identifier: "America/New_York")!)
            #expect(try far.snapshot().chats.count == 2)
        }
    }

    @Test func aTimeZoneChangeDuringACaptureStoresNothing() throws {
        try withScratch { root in
            let clock = Clock(taipei)
            let library = LoadedLibrary(root: root, zone: clock.zone)
            #expect(throws: ReadFailure("source_changed")) {
                try library.update(at: start, read: {
                    clock.zone = tokyo
                    return LoadedTranscript(initial, title: "B")
                })
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(LoadedLibrary.journalName).path))
        }
    }

    @Test func aPageCannotContinueInAnotherTimeZone() throws {
        try withScratch { root in
            try raw.write(to: root.appendingPathComponent("random.txt"))
            let queries = QuerySession()
            let account = try LoadedLibrary(root: root, zone: taipei).snapshot()
            var request = Query(.history, chatID: account.chats[0].chatID, limit: 1)
            request.cursor = try queries.read(request, from: [account]).nextCursor
            #expect(request.cursor != nil)
            let moved = try LoadedLibrary(root: root, zone: tokyo).snapshot()
            #expect(throws: ReadFailure("source_changed")) { try queries.read(request, from: [moved]) }
        }
    }

    @Test func anExportInASecondTimeZoneIsRefusedByOldReadersToo() throws {
        try withScratch { root in
            _ = try LoadedLibrary(root: root, zone: taipei)
                .update(at: start, read: { LoadedTranscript([extra, extra, initial[0]], title: "A") })
            try raw.write(to: root.appendingPathComponent("saved-in-tokyo.txt"))
            let saved = try LoadedLibrary(root: root, zone: tokyo).update(at: start, read: { LoadedTranscript(initial, title: "B") })
            #expect(saved.status == "current")
            let file = try Data(contentsOf: root.appendingPathComponent(LoadedLibrary.journalName))
            #expect(try (JSONSerialization.jsonObject(with: file) as? [String: Any])?["schema"] as? Int == 2)
        }
    }

    @Test func anExportThatWasAwayForAWhileKeepsItsTimeZone() throws {
        try withScratch { root in
            let first = root.appendingPathComponent("first.txt")
            try raw.write(to: first)
            let home = LoadedLibrary(root: root, zone: taipei)
            _ = try home.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            try FileManager.default.removeItem(at: first)
            let others = (1...3).map { BackgroundRow("另一個聊天室的第 \($0) 筆", minute: 600 + $0) }
            let text = "2026.12.14 星期一\n" + others.enumerated().map { "10:0\($0 + 1) \($1.text)\n" }.joined()
            try Data(text.utf8).write(to: root.appendingPathComponent("second.txt"))
            _ = try home.update(at: start, read: { LoadedTranscript(others, title: "C") })
            try raw.write(to: first)
            let visible = LoadedTranscript(later(initial + [extra], by: 60), title: "B")
            #expect(try LoadedLibrary(root: root, zone: tokyo).update(at: start, read: { visible }).status == "updated")
        }
    }
}
