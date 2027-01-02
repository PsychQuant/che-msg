import Darwin
import Foundation
import Testing
@testable import LineLocalReader

struct BackgroundUpdateTests {
    func samples(_ strings: [String]) -> [BackgroundRow] { strings.map { BackgroundRow($0, minute: 620) } }

    // spectra-scenario: line-background-export / Preserve a repeated message
    // spectra-scenario: line-background-export / Preserve a repeated message / Repeated line
    @Test func verifyContiguousOverlapNotMessageUniqueness() throws {
        var history = samples(["較早", "週三讀書會在門口集合", "記得帶書", "好"])
        let window = samples(["週三讀書會在門口集合", "記得帶書", "好", "好"])
        for _ in 0..<2 {
            let count = try Overlap.verified(history, window)
            history += window.dropFirst(count)
        }
        #expect(history.map(\.text) == ["較早", "週三讀書會在門口集合", "記得帶書", "好", "好"])
        let next = samples(["記得帶書", "好", "好", "收到"])
        #expect(try Overlap.verified(history, next) == 3)
    }

    let sample = "2026.12.14 星期一\n10:20 週三讀書會在門口集合\n10:20 記得帶書\n10:20 好\n"
    let moment = Date(timeIntervalSince1970: 1_800_000_000)

    // spectra-scenario: line-background-export / Keep the original
    // spectra-scenario: line-background-export / Keep the original / Immutable source
    @Test func commitOnlyTheNewRecordsAndLeaveBaseReadOnly() throws {
        try withScratch { root in
            let base = root.appendingPathComponent("original.txt")
            let bytes = Data(sample.utf8)
            try bytes.write(to: base)
            try #require(chmod(base.path, 0o400) == 0)
            let store = BackgroundStore(source: ExportReader(root: base, zone: taipei), support: root)
            let visible = samples(["週三讀書會在門口集合", "記得帶書", "好", "好"])
            let preview = try store.update(visible, at: moment, commit: false)
            #expect(preview.added == 0 && preview.pending == 1)
            let folder = root.appendingPathComponent("background")
            #expect(!FileManager.default.fileExists(atPath: folder.path))
            let saved = try store.update(visible, at: moment, commit: true)
            #expect(saved.added == 1 && saved.matched == 3 && saved.pending == 0)
            let first = try store.snapshot()
            #expect(first.chats[0].messages.count == 4)
            #expect(first.chats[0].messages.prefix(2).allSatisfy { $0.text == "好" })
            #expect(try store.update(visible, at: moment, commit: true).added == 0)
            #expect(try store.snapshot().revision == first.revision)
            #expect(try Data(contentsOf: base) == bytes)
            var info = stat()
            #expect(lstat(base.path, &info) == 0 && info.st_mode & 0o777 == 0o400)
            #expect(lstat(folder.path, &info) == 0 && info.st_mode & 0o777 == 0o700)
            let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            let journal = try #require(files.first { $0.pathExtension == "json" })
            #expect(lstat(journal.path, &info) == 0 && info.st_mode & 0o777 == 0o600)
            #expect(!String(decoding: try Data(contentsOf: journal), as: UTF8.self).contains("記得帶書"))
            #expect(!String(decoding: try lineJSON(saved), as: UTF8.self).contains("好"))
        }
    }

    @Test func previewChecksClockAndRevalidatesItsSourceWithoutWriting() throws {
        try withScratch { root in
            let base = root.appendingPathComponent("sample.txt")
            try Data(sample.utf8).write(to: base)
            let store = try BackgroundStore(source: ExportReader(root: base, zone: taipei), support: root).pinned()
            let view = samples(["週三讀書會在門口集合", "記得帶書", "好", "新資料"])
            #expect(throws: ReadFailure("clock_changed")) {
                try store.update(view, at: Date(timeIntervalSince1970: 0), commit: false)
            }
            #expect(throws: ReadFailure("source_changed")) {
                try store.update(view, at: moment, commit: false) {
                    try Data((sample + "10:25 其他\n").utf8).write(to: base, options: .atomic)
                }
            }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent("background").path))
        }
    }

    @Test func observationsAreNeverReportedAsSentDatesOrNativeData() throws {
        try withScratch { root in
            let base = root.appendingPathComponent("original.txt")
            try Data(sample.utf8).write(to: base)
            let store = BackgroundStore(source: ExportReader(root: base, zone: taipei), support: root)
            let queries = QuerySession()
            let account = try store.snapshot()
            let request = Query(.history, chatID: account.chats[0].chatID, limit: 1)
            let previous = try queries.read(request, from: [account])
            #expect(previous.source == "line-background" && previous.partial)
            let visible = samples(["週三讀書會在門口集合", "記得帶書", "好", "稍後見"])
            _ = try store.update(visible, at: moment, commit: true)
            let updated = try store.snapshot()
            var stale = request
            let token = try #require(previous.nextCursor)
            stale.cursor = token
            #expect(throws: ReadFailure("source_changed")) { try queries.read(stale, from: [updated]) }
            let newest = try queries.read(request, from: [updated])
            #expect(newest.accessPath == "background-file" && newest.source == "line-background")
            #expect(newest.partialReasons.contains("observed_time"))
            #expect(newest.partialReasons.contains("loaded_messages_only"))
            let json = try #require(JSONSerialization.jsonObject(with: lineJSON(newest)) as? [String: Any])
            let row = try #require((json["items"] as? [[String: Any]])?.first)
            #expect(row["text"] as? String == "稍後見")
            #expect(row["sent_at"] is NSNull && row["observed_at"] != nil)
            #expect(row["displayed_time"] as? String == "10:20")
            #expect(json["attachments_included"] as? Bool == false)
            let hits = try queries.read(Query(.search, chatID: account.chats[0].chatID, query: "稍後"), from: [updated])
            #expect(hits.ids == newest.ids)
        }
    }

    // spectra-scenario: line-ax-export / Keep stored rows when the Mac changes its time zone / The update file of one export
    @Test func updatesContinueInAnotherTimeZone() throws {
        try withScratch { root in
            let base = root.appendingPathComponent("original.txt")
            try Data(sample.utf8).write(to: base)
            let home = BackgroundStore(source: ExportReader(root: base, zone: taipei), support: root)
            let away = BackgroundStore(source: ExportReader(root: base, zone: tokyo), support: root)
            let texts = ["週三讀書會在門口集合", "記得帶書", "好", "稍後見"]
            _ = try home.update(samples(texts), at: moment, commit: true)
            let visible = (texts + ["到了"]).map { BackgroundRow($0, minute: 680) }
            #expect(throws: ReadFailure("history_gap")) {
                try away.update(samples(texts + ["到了"]), at: moment, commit: true)
            }
            #expect(try away.update(visible, at: moment, commit: false).pending == 1)
            let saved = try away.update(visible, at: moment, commit: true)
            #expect(saved.matched == 4 && saved.added == 1)
            let account = try away.snapshot()
            #expect(account.timeZone == tokyo && account.chats[0].messages.map(\.displayedZone).prefix(2) == ["Asia/Tokyo", "Asia/Taipei"])
            #expect(try home.snapshot().chats[0].messages.map(\.sentAt) == account.chats[0].messages.map(\.sentAt))
        }
    }

    @Test func aMatchWithoutNewRowsNeedsTimesToNameTheZoneAndNoClock() throws {
        try withScratch { root in
            let base = root.appendingPathComponent("original.txt")
            try Data(sample.utf8).write(to: base)
            let home = BackgroundStore(source: ExportReader(root: base, zone: taipei), support: root)
            let away = BackgroundStore(source: ExportReader(root: base, zone: tokyo), support: root)
            let texts = ["週三讀書會在門口集合", "記得帶書", "好"]
            // Text alone matches in every zone, so it says nothing about this one.
            #expect(try away.update(texts.map { BackgroundRow($0) }, at: moment, commit: true).status == "current")
            let behind = Date(timeIntervalSince1970: 0)
            #expect(try home.update(samples(texts), at: behind, commit: true).status == "current")
            #expect(try away.snapshot().chats[0].messages.map(\.sentAt) == home.snapshot().chats[0].messages.map(\.sentAt))
        }
    }

    @Test func exportWithATimeThatTheNewZoneSkipsStaysReadable() throws {
        try withScratch { root in
            let texts = ["美國這一天沒有這個時刻", "記得帶書", "好"]
            let rows = texts.map { BackgroundRow($0, minute: 150) }
            for (name, head) in [("mac.txt", "2026.03.08 星期日\n"), ("phone.txt", "[LINE] B的聊天記錄\n儲存日期：2026/12/14 10:00\n\n2026/03/08（週日）\n")] {
                let base = root.appendingPathComponent(name)
                let separator = name == "mac.txt" ? " " : "\t"
                try Data((head + texts.map { "02:30" + separator + (separator == "\t" ? "A\t" : "") + $0 + "\n" }.joined()).utf8)
                    .write(to: base)
                let known = name == "mac.txt" ? rows : rows.map { BackgroundRow("A " + $0.text, minute: $0.minute) }
                let home = BackgroundStore(source: ExportReader(root: base, zone: taipei), support: root)
                // Nothing is new, and the match still says which zone the file is in.
                #expect(try home.update(known, at: moment, commit: true).status == "current")
                let far = BackgroundStore(source: ExportReader(root: base, zone: TimeZone(identifier: "America/New_York")!), support: root)
                #expect(try far.snapshot().chats[0].messages.map(\.sentAt) == home.snapshot().chats[0].messages.map(\.sentAt))
                // 02:30 on 8 March in Taipei is 13:30 on 7 March in New York.
                let visible = known.map { BackgroundRow($0.text, minute: 810) } + [BackgroundRow("新訊息", minute: 820)]
                #expect(try far.update(visible, at: moment, commit: true).added == 1)
            }
        }
    }

    @Test func scopeCannotFollowAnotherBaseWithSameNameAndBytes() throws {
        try withScratch { root in
            let fm = FileManager.default
            func make(_ name: String) throws -> BackgroundStore {
                let folder = root.appendingPathComponent(name)
                try fm.createDirectory(at: folder, withIntermediateDirectories: false)
                let file = folder.appendingPathComponent("chat.txt")
                try Data(sample.utf8).write(to: file)
                return BackgroundStore(source: ExportReader(root: file, zone: taipei), support: root)
            }
            let first = try make("one")
            let second = try make("two")
            let visible = samples(["週三讀書會在門口集合", "記得帶書", "好", "只限原本的檔案"])
            try #require(try first.update(visible, at: moment, commit: true).added == 1)
            #expect(try second.snapshot().chats[0].messages.count == 3)
            let unrelatedURL = root.appendingPathComponent("background/unrelated.json")
            let unrelated = Data("unrelated".utf8)
            try unrelated.write(to: unrelatedURL)
            #expect(try second.update(visible, at: moment, commit: true).added == 1)
            #expect(try Data(contentsOf: unrelatedURL) == unrelated)
        }
    }

    @Test func ambiguousBaseAndChangedJournalCannotCommit() throws {
        try withScratch { root in
            let fm = FileManager.default
            let folder = root.appendingPathComponent("exports")
            try fm.createDirectory(at: folder, withIntermediateDirectories: false)
            let store = BackgroundStore(source: ExportReader(root: folder, zone: taipei), support: root)
            try Data(sample.utf8).write(to: folder.appendingPathComponent("first.txt"))
            let extra = folder.appendingPathComponent("second.txt")
            try Data("not a chat".utf8).write(to: extra)
            let visible = samples(["週三讀書會在門口集合", "記得帶書", "好", "OK"])
            #expect(throws: ReadFailure("select_one_export")) {
                try store.update(visible, at: moment, commit: true)
            }
            try fm.removeItem(at: extra)
            try #require(try store.update(visible, at: moment, commit: true).added == 1)
            let contents = try fm.contentsOfDirectory(at: root.appendingPathComponent("background"), includingPropertiesForKeys: nil)
            let journal = try #require(contents.first { $0.pathExtension == "json" })
            try Data("malformed".utf8).write(to: journal)
            #expect(throws: ReadFailure("invalid_journal")) { try store.snapshot() }
            #expect(throws: ReadFailure("invalid_journal")) { try store.update(visible, at: moment, commit: true) }
            #expect(try Data(contentsOf: journal) == Data("malformed".utf8))
        }
    }

    @Test func neverMixConversationsOrOverwriteChangedSource() throws {
        try withScratch { root in
            let base = root.appendingPathComponent("selected.txt")
            try Data(sample.utf8).write(to: base)
            let store = BackgroundStore(source: ExportReader(root: base, zone: taipei), support: root)
            let visible = samples(["週三讀書會在門口集合", "記得帶書", "好", "OK"])
            #expect(throws: ReadFailure("view_changed")) {
                try store.update(visible, at: moment, commit: true) { throw ReadFailure("view_changed") }
            }
            try #require(try store.update(visible, at: moment, commit: true).added == 1)
            let before = try store.snapshot().revision
            #expect(throws: ReadFailure("history_gap")) {
                try store.update(samples(["X", "Y", "Z"]), at: moment, commit: true)
            }
            #expect(try store.snapshot().revision == before)
            try Data((sample + "11:20 新的匯出檔\n").utf8).write(to: base)
            #expect(throws: ReadFailure("source_changed")) { try store.snapshot() }
        }
    }

    @Test func desktopClockOnlyMatchesAndWeakEvidenceAreRefused() throws {
        let h = (0..<8).map { BackgroundRow("原始合成訊息第\($0)筆", minute: 600 + $0) }
        for indices in [[0,1,2,3,4,5,6], [3,4,5,6], [1,3,5], [7]] {
            var v = h
            for i in indices { v[i] = BackgroundRow("不同\(i)", minute: 600 + i) }
            #expect(throws: ReadFailure.self) { try Overlap.desktop(h, v) }
        }
        var v = h
        v[3] = BackgroundRow("不同顯示方式", minute: 603)
        #expect(try Overlap.desktop(h, v).exact == 7)
        let nonUnique = h + h
        #expect(throws: ReadFailure("ambiguous_overlap")) { try Overlap.desktop(nonUnique, v) }
        v[3] = BackgroundRow("不一致", minute: 610)
        #expect(throws: ReadFailure("history_gap")) { try Overlap.desktop(h, v) }
    }

    // spectra-scenario: line-background-export / Fail closed on uncertain source
    // spectra-scenario: line-background-export / Fail closed on uncertain source / Disjoint history
    @Test func rejectUncertainMatches() {
        for (history, visible) in [
            (["A", "B"], ["X", "Y"]),
            (["A", "B", "C"], ["B", "C", "D"]),
            (["A", "B", "C", "D"], ["B", "C", "E"]),
            (["A", "B", "C", "A", "B", "C"], ["A", "B", "C", "D"]),
            (["A", "B", "C"], ["A", "B", "C", "A", "B", "C", "X"]),
            (["A", "B", "C"], ["A", "B", "C", ""]),
            (["好", "好", "好"], ["好", "好", "好", "好"]),
        ] {
            #expect(throws: ReadFailure.self) { try Overlap.verified(samples(history), samples(visible)) }
        }
        let history = samples(["A", "B", "C"])
        #expect(throws: ReadFailure.self) {
            try Overlap.verified(history, [BackgroundRow("A", minute: 615)] + samples(["B", "C", "D"]))
        }
    }
}
