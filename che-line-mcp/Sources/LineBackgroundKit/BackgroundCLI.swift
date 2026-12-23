import Foundation
import LineLocalReader

protocol BackgroundInput {
    var frontmost: Bool? { get }
    func inspect(detail: Bool) -> Inspection
    func stableRows() throws -> [PanelSample]
}

extension PassiveLINE: BackgroundInput {}

package enum BackgroundCLI {
    private enum Mode: String { case inspect, check, verify, sync, watch }

    private static let usage = """
    line-background --setup | --check-accessibility
    line-background inspect [--rows]
      只檢查 LINE 公開的控制項種類，不讀訊息。
    line-background check
      在背景讀取選定訊息清單，只列出欄位與筆數統計，不寫入。
    line-background verify [--counts] [匯出檔絕對路徑]
      在本機比對目前已載入的對話和指定匯出檔，不儲存新訊息。
    line-background sync [匯出檔絕對路徑]
      比對成功後只儲存新增紀錄。未指定路徑時專用目錄必須只有一份匯出檔。
    line-background watch [匯出檔絕對路徑]
      每 15 秒檢查，LINE 在前景時暫停。按 Ctrl+C 停止，不安裝常駐服務。
    """

    package static func run(_ arguments: [String]) -> Int32 {
        if let code = LinePermission.run(arguments) { return code }
        return execute(arguments, open: { try PassiveLINE() }) { text in
            try? FileHandle.standardOutput.write(contentsOf: Data((text + "\n").utf8))
        }
    }

    static func execute(_ arguments: [String], open: () throws -> any BackgroundInput,
                        storeFor: (URL?) -> BackgroundStore = { BackgroundStore(base: $0) },
                        next: () -> Bool = { Thread.sleep(forTimeInterval: 15); return true },
                        emit: (String) -> Void) -> Int32 {
        if arguments == ["--help"] || arguments == ["-h"] { emit(usage); return 0 }
        let counts = arguments.starts(with: ["verify", "--counts"])
        let arguments = counts ? ["verify"] + arguments.dropFirst(2) : arguments
        let detail = arguments == ["inspect", "--rows"]
        guard let first = arguments.first, let mode = Mode(rawValue: first),
              detail || arguments.count == 1 || (arguments.count == 2 && [.verify, .sync, .watch].contains(mode))
        else { return invalid() }
        var base: URL?
        if arguments.count == 2 && !detail {
            let path = arguments[1]
            guard path.first == "/", path.lowercased().hasSuffix(".txt"),
                  path.split(separator: "/").allSatisfy({ $0 != "." && $0 != ".." }) else { return invalid() }
            base = URL(fileURLWithPath: path)
        }

        func report(_ item: some Encodable) throws {
            emit(String(decoding: try lineJSON(item), as: UTF8.self))
        }
        do {
            let line = try open()
            switch mode {
            case .inspect:
                try report(line.inspect(detail: detail))
            case .check:
                let profile = PanelProfile(try line.stableRows())
                try report(profile)
                if profile.status != "visible_rows" { return 3 }
            case .verify, .sync, .watch:
                let store = try storeFor(base).pinned()
                // Refuse missing, ambiguous or changed bases before reading
                // any LINE content, including on a new watch session.
                let engine = SyncEngine(store: store)
                if counts {
                    let known = try store.referenceRows()
                    let samples = try line.stableRows()
                    var totals = ComparisonCounts(samples: samples, history: known)
                    do {
                        let proof = try engine.poll(sample: samples, commit: false, read: line.stableRows)
                        totals.verification = proof.status
                        totals.verifiedMatches = proof.matched
                        totals.pending = proof.pending
                    } catch let failure as ReadFailure where [
                        "history_gap", "ambiguous_overlap", "insufficient_overlap", "unreadable_row",
                        "text_unavailable", "unsupported_row"
                    ].contains(failure.reason) {
                        guard try line.stableRows() == samples else { throw ReadFailure("view_changed") }
                        totals.verification = failure.reason
                    }
                    try store.validateSelection()
                    try report(totals)
                    return 0
                }
                _ = try store.snapshot()
                if mode == .watch {
                    var watch = Watch(engine: engine)
                    var pause: String?
                    while true {
                        let front = line.frontmost
                        let previous = pause
                        do {
                            pause = front == true ? "paused_frontmost" : nil
                            if let result = try watch.poll(frontmost: front, read: line.stableRows) {
                                try report(result)
                            }
                        } catch let failure as ReadFailure where failure.reason == "pane_missing" {
                            // Drop the cached frame, but keep the pinned file and UI identity.
                            watch = Watch(engine: engine)
                            pause = "paused_no_window"
                        }
                        if let pause, pause != previous { emit("{\"status\":\"\(pause)\"}") }
                        if !next() { break }
                    }
                } else {
                    try report(engine.poll(commit: mode == .sync, read: line.stableRows))
                }
            }
            return 0
        } catch {
            let reason = (error as? ReadFailure)?.reason ?? "unavailable"
            let allowed: Set<String> = [
                "accessibility_required", "line_not_identified", "line_not_background", "pane_missing",
                "panel_open", "pane_ambiguous", "view_changed", "empty_view", "unsupported_row",
                "view_too_large", "history_gap", "ambiguous_overlap", "insufficient_overlap", "unreadable_row",
                "text_unavailable", "invalid_journal", "clock_changed", "incomplete_base", "select_one_export",
                "journal_full", "unsafe_output", "output_unavailable", "output_exists", "output_changed",
                "source_changed", "export_missing", "unsafe_export", "export_too_large", "unsupported_export",
                "archive_busy"
            ]
            let code = allowed.contains(reason) ? reason : "unavailable"
            emit("{\"status\":\"\(code)\"}")
            return 3
        }
    }

    private static func invalid() -> Int32 {
        try? FileHandle.standardError.write(contentsOf: Data((usage + "\n").utf8))
        return 2
    }
}
