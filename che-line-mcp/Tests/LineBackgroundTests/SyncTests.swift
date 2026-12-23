import Foundation
import Testing
@testable import LineLocalReader
@testable import LineBackgroundKit

struct SyncTests {
    private func scratch(_ test: (BackgroundStore) throws -> Void) throws {
        let folder = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
            .appendingPathComponent("line-bg-" + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: folder) }
        let base = folder.appendingPathComponent("baseline.txt")
        let input = "2025.01.01 星期三\n09:00 明天在路口見面\n09:01 會準時到嗎\n09:02 會\n"
        try Data(input.utf8).write(to: base)
        try test(BackgroundStore(source: ExportReader(root: base), support: folder))
    }
    let rows = ["09:00 明天在路口見面", "09:01 會準時到嗎", "09:02 會", "09:02 會"].map {
        PanelSample(fields: ["cell_title": $0, "row_title": $0])
    }

    // spectra-scenario: line-background-export / Unavailable source
    // spectra-scenario: line-background-export / Unavailable source / LINE is closed
    @Test func noRunningClientNeverStartsAnotherSource() throws {
        var output: [String] = []
        for args in [["inspect"], ["check"], ["verify"], ["sync"], ["watch"]] {
            let exit = BackgroundCLI.execute(args, open: { throw ReadFailure("line_not_identified") },
                                             emit: { output.append($0) })
            #expect(exit == 3)
            #expect(output.last == "{\"status\":\"line_not_identified\"}")
        }
        _ = BackgroundCLI.execute(["check"], open: { throw ReadFailure("private-DONT-LOG") },
                                  emit: { output.append($0) })
        #expect(output.last == "{\"status\":\"unavailable\"}")
    }

    private final class SimulatedLINE: BackgroundInput {
        var frontmost: Bool? = false
        var data: [PanelSample] = []
        var accesses = 0
        var missing = false
        func inspect(detail: Bool) -> Inspection {
            Inspection(frontmostBefore: false, frontmostAfter: false, windows: 1, truncated: false, nodes: [])
        }
        func stableRows() throws -> [PanelSample] {
            accesses += 1
            guard frontmost == false else { throw ReadFailure("line_not_background") }
            if missing { throw ReadFailure("pane_missing") }
            return data
        }
    }

    @Test func missingWindowPausesOnlyWatchAndRechecksBeforeSaving() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            let fake = SimulatedLINE()
            fake.data = rows
            fake.missing = true
            var output: [String] = []
            let verify = BackgroundCLI.execute(["verify"], open: { fake }, storeFor: { _ in store },
                                               emit: { output.append($0) })
            #expect(verify == 3)
            #expect(output == ["{\"status\":\"pane_missing\"}"])
            output.removeAll()
            var checks = 0
            let watch = BackgroundCLI.execute(["watch"], open: { fake }, storeFor: { _ in store }, next: {
                checks += 1
                if checks == 2 { fake.missing = false }
                return checks < 3
            }, emit: { output.append($0) })
            #expect(watch == 0)
            #expect(checks == 3)
            #expect(output.first == "{\"status\":\"paused_no_window\"}")
            #expect(output.count == 2 && output.last?.contains("\"status\":\"updated\"") == true)
            #expect(try store.snapshot().chats[0].messages.count == 4)
        }
    }

    @Test func offlineLifecycleDoesNotRebindToAnotherExport() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            let fake = SimulatedLINE()
            fake.data = self.rows
            fake.frontmost = true
            var tick = 0
            var log: [String] = []
            let rc = BackgroundCLI.execute(["watch"], open: { fake }, storeFor: { _ in store }, next: {
                tick += 1
                if tick == 1 {
                    #expect(fake.accesses == 0)
                    let replacement = "2025.01.01 星期三\n10:00 不同聊天室的第一筆\n10:01 新的內容\n10:02 好\n"
                    try! Data(replacement.utf8).write(to: store.source.root)
                    fake.frontmost = false
                    fake.data = ["10:00 不同聊天室的第一筆", "10:01 新的內容", "10:02 好", "10:03 不可寫入"].map {
                        PanelSample(fields: ["cell_title": $0])
                    }
                }
                return tick < 3
            }, emit: { log.append($0) })
            #expect(rc == 3)
            #expect(fake.accesses == 0)
            #expect(log.last == "{\"status\":\"source_changed\"}")
            #expect(try store.snapshot().chats[0].messages.count == 3)
            #expect(!log.joined().contains("不可寫入"))
        }
    }

    @Test func comparisonCountsFlagUnverifiedMatchesAndNeverPersist() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            let fake = SimulatedLINE()
            func report(_ labels: [String]) throws -> [String: Any] {
                fake.data = labels.map { PanelSample(fields: ["cell_value": $0]) }
                var output = ""
                let rc = BackgroundCLI.execute(["verify", "--counts"], open: { fake },
                    storeFor: { _ in store }, emit: { output = $0 })
                #expect(rc == 0 && !output.contains("路口") && !output.contains("測試內文"))
                return try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
            }
            let visible = ["今天", "明天在路口見面, 上午9:00", "會準時到嗎, 上午9:01", "會, 上午9:02",
                           "以下為尚未閱讀的訊息", "測試內文, 上午9:03"]
            let matched = try report(visible)
            #expect(matched["verification"] as? String == "matched")
            #expect(matched["verified_matches"] as? Int == 3)
            #expect(matched["pending"] as? Int == 1)
            let gap = try report(["別的, 上午09:00", "無關, 上午09:01", "其他, 上午09:02"])
            #expect(gap["verification"] as? String == "history_gap")
            #expect(gap["pending"] == nil && gap["verified_matches"] == nil)
            #expect(!FileManager.default.fileExists(atPath: store.support.appendingPathComponent("background").path))
        }
    }

    // spectra-scenario: line-background-export / Separate dry-run evidence from actual storage
    // spectra-scenario: line-background-export / Separate dry-run evidence from actual storage / Missing row before the final record
    @Test func unreadableRowBeforeFinalRecordDoesNotAuthorizeTwoCandidates() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            let fake = SimulatedLINE()
            fake.data = ["明天在路口見面, 上午9:00", "會, 上午9:02", "第一筆候選, 上午9:03", "第二筆候選, 上午9:04"]
                .map { PanelSample(fields: ["cell_value": $0]) }
            fake.data.insert(PanelSample(fields: [:], unavailable: true), at: 1)
            var output = ""
            let rc = BackgroundCLI.execute(["verify", "--counts"], open: { fake }, storeFor: { _ in store },
                                           emit: { output = $0 })
            #expect(rc == 0)
            let stats = try #require(JSONSerialization.jsonObject(with: Data(output.utf8)) as? [String: Any])
            #expect(stats["reference_end_matches"] as? Int == 1)
            #expect(stats["contiguous_reference_rows"] as? Int == 1)
            #expect(stats["blocked_by_missing_rows"] as? Bool == true)
            #expect(stats["trailing_known"] as? Int == 2)
            #expect(stats["verification"] as? String == "history_gap")
            #expect(stats["pending"] == nil && stats["verified_matches"] == nil)
            #expect(!output.contains("候選") && !output.contains("明天"))
            #expect(try store.snapshot().chats[0].messages.count == 3)
            #expect(!FileManager.default.fileExists(atPath: store.support.appendingPathComponent("background").path))
        }
    }

    @Test func endToEndWithOnlySyntheticRows() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            let fake = SimulatedLINE()
            fake.data = self.rows
            var output: [String] = []
            func run(_ mode: String) -> Int32 {
                BackgroundCLI.execute([mode], open: { fake }, storeFor: { _ in store }, next: { false },
                                      emit: { output.append($0) })
            }
            #expect(run("inspect") == 0)
            #expect(fake.accesses == 0)
            #expect(run("check") == 0)
            #expect(run("verify") == 0)
            #expect(try store.snapshot().chats[0].messages.count == 3)
            #expect(run("sync") == 0)
            #expect(run("watch") == 0)
            #expect(try store.snapshot().chats[0].messages.count == 4)
            let statuses = try output.map { value in
                try #require((JSONSerialization.jsonObject(with: Data(value.utf8)) as? [String: Any])?["status"] as? String)
            }
            #expect(statuses == ["inspected", "visible_rows", "matched", "updated", "current"])
            #expect(!output.joined().contains("明天在路口見面"))
        }
    }

    @Test func desktopAlignmentKeepsNewDuplicatesAndRefusesHoles() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            let extra = "09:03 我 訊息四\n09:04 阿 明 最後的訊息\n"
            let file = try FileHandle(forWritingTo: store.source.root)
            try file.seekToEnd()
            try file.write(contentsOf: Data(extra.utf8))
            try file.close()
            let engine = SyncEngine(store: try store.pinned())
            func label(_ text: String) -> PanelSample { PanelSample(fields: ["cell_value": text]) }
            let gap = PanelSample(fields: [:], unavailable: true)
            let repeated = label("小青, 下午, 晚上都行, 上午9:05")
            let frame = [gap, label("今天"), label("明天在路口見面, 上午9:00"), label("會準時到嗎, 上午9:01"),
                         label("會, 上午9:02"), label("訊息四, 上午9:03, 已讀"), label("阿 明, 最後的訊息, 上午9:04"),
                         label("以下為尚未閱讀的訊息"), repeated, repeated]
            let dry = try engine.poll(commit: false) { frame }
            #expect(dry.matched == 4 && dry.pending == 2 && dry.added == 0)
            #expect(try store.snapshot().chats[0].messages.count == 5)
            for replacement in [gap, label("訊息四, 上午9:07, 已讀")] {
                var bad = frame
                bad[5] = replacement
                #expect(throws: ReadFailure.self) { try engine.poll(commit: true) { bad } }
            }
            var missing = frame
            missing[8] = gap
            #expect(throws: ReadFailure.self) { try engine.poll(commit: true) { missing } }
            var conflict = frame
            conflict[6] = label("陌生人, 新的文字, 上午9:04")
            #expect(throws: ReadFailure.self) { try engine.poll(commit: true) { conflict } }
            #expect(try store.snapshot().chats[0].messages.count == 5)
            #expect(try engine.poll(commit: true) { frame }.added == 2)
            #expect(try engine.poll(commit: true) { frame }.added == 0)
            let history = try store.snapshot().chats[0].messages
            #expect(history.count == 7)
            #expect(history[0].text == "小青, 下午, 晚上都行")
            #expect(history[0].messageID != history[1].messageID)
        }
    }

    @Test func largeOfflineExportWithSmallVisibleWindow() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            var text = "2025.01.01 星期三\n"
            for number in 0..<100_000 { text += "09:00 合成紀錄第\(number)筆\n" }
            let bytes = Data(text.utf8)
            try bytes.write(to: store.source.root)
            let fresh = PanelSample(fields: ["cell_title": "09:00 同一分鐘的下一筆"])
            let window = (99_990..<100_000).map {
                PanelSample(fields: ["cell_title": "09:00 合成紀錄第\($0)筆"])
            } + [fresh, fresh]
            let fixed = try store.pinned()
            var watch = Watch(engine: SyncEngine(store: fixed))
            let result = try #require(try watch.poll(frontmost: false) { window })
            #expect(result.matched == 10 && result.added == 2)
            for _ in 0..<20 {
                #expect(try watch.poll(frontmost: false) { window } == nil)
            }
            let history = try fixed.snapshot().chats[0].messages
            #expect(history.count == 100_002)
            #expect(history[0].messageID != history[1].messageID)
            #expect(try Data(contentsOf: store.source.root) == bytes)
        }
    }

    @Test func monitoringPausesAndRevalidatesBeforeWriting() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            var watcher = Watch(engine: SyncEngine(store: store))
            var reads = 0
            func sample() -> [PanelSample] { reads += 1; return rows }
            #expect(try watcher.poll(frontmost: true, read: sample) == nil)
            #expect(reads == 0)
            #expect(throws: ReadFailure("line_not_identified")) {
                try watcher.poll(frontmost: nil, read: sample)
            }
            #expect(try watcher.poll(frontmost: false, read: sample)?.added == 1)
            let first = reads
            #expect(try watcher.poll(frontmost: false, read: sample) == nil)
            #expect(reads == first + 1)
            #expect(try watcher.poll(frontmost: true, read: sample) == nil)
            #expect(try watcher.poll(frontmost: false, read: sample)?.added == 0)
        }
    }

    @Test func commitOnChangeOnlyAndRejectSwitchedChat() throws {
        try scratch { (store: BackgroundStore) throws -> Void in
            let engine = SyncEngine(store: store)
            #expect(try engine.poll(commit: false) { rows }.pending == 1)
            #expect(try store.snapshot().chats[0].messages.count == 3)
            #expect(try engine.poll(commit: true) { rows }.added == 1)
            #expect(try engine.poll(commit: true) { rows }.added == 0)
            var calls = 0
            let more = rows + [PanelSample(fields: ["cell_title": "09:03 綠色", "row_title": "09:03 綠色"])]
            #expect(throws: ReadFailure("view_changed")) {
                try engine.poll(commit: true) {
                    calls += 1
                    return calls == 1 ? more : rows
                }
            }
            #expect(try store.snapshot().chats[0].messages.count == 4)
            #expect(try engine.poll(commit: true) { more }.added == 1)
            #expect(try store.snapshot().chats[0].messages.first?.text == "綠色")
        }
    }

    @Test func rejectUnverifiedTextAndRedactDiagnostics() throws {
        let unknown = PanelSample(fields: ["SecretName": "不要顯示"])
        let profile = PanelProfile(rows + [unknown])
        let output = String(decoding: try lineJSON(profile), as: UTF8.self)
        #expect(!output.contains("不要顯示") && !output.contains("SecretName") && !output.contains("路口"))
        #expect(profile.withTime["cell_title"] == 4)
        try scratch { (store: BackgroundStore) throws -> Void in
            let engine = SyncEngine(store: store)
            for bad in [[], [unknown], rows + [unknown],
                        rows + [PanelSample(fields: ["cell_title": "09:03 X", "row_title": "09:03 Y"])]] {
                #expect(throws: ReadFailure.self) { try engine.poll(commit: true) { bad } }
                #expect(try store.snapshot().chats[0].messages.count == 3)
            }
        }
    }
}
