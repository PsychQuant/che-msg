import ApplicationServices
import Foundation
import LineLocalReader
import LineChatKit

struct Outcome: Encodable {
    let status: String
    var controls: Inspection?
    var menuBar: MenuBarInspection?
    var navigation: FolderStatus?
    var menu: Inspection?
    var actions: [String]?
    var recoveryToken: String?
    var messageCount: Int?
    var skippedCount: Int?
    var success: Bool { ["inspected", "panel_ready", "panel_cancelled", "name_verified_and_cancelled", "saved"].contains(status) }
}

private enum SaveOption: String {
    case navigate = "--current-panel", choose = "--choose-folder", guided = "--guided"
}

package enum Capture {
    package static func run(_ arguments: [String], prepareShortcut: PrepareShortcut? = nil) -> Int32 {
        if let code = LinePermission.run(arguments) { return code }
        let usage = """
        line-capture --setup | --check-accessibility
        line-capture inspect [--wait-menu]
          只檢查 LINE 控制項。加上 --wait-menu 時等候你自行展開聊天選單，最久 150 秒。
        line-capture panel
          限已選取的聊天室。等候 LINE 在前景，開到儲存視窗就停止，不會存檔。
        line-capture test-panel [--cancel-current-panel | --check-name]
          在背景開啟並取消儲存視窗。會暫時隱藏 LINE，只在指定 --check-name 時測試隨機檔名，不存檔。
        line-capture save
          在背景讀取目前已載入的訊息。能核對才接續，資料不足時停止，不開啟儲存視窗。
        line-capture save --guided
          先顯示專用路徑。你展開「⋮」並在儲存視窗選擇資料夾，程式核對後另存。
        line-capture save --current-panel
          只接續已開啟的 LINE 儲存視窗。核對欄位後，以 ⌘⇧G 選擇一次性私有目錄。
        line-capture save --choose-folder
          由你在現有的 LINE 儲存視窗選擇畫面提示的專用資料夾，等候最多 5 分鐘，程式不送按鍵。
        line-capture save --finish LINE-<UUID>
          只驗證專用資料夾中尚未完成的單一匯出檔。不會開啟或操作 LINE。
        互動模式（panel、--guided、--current-panel、--choose-folder）請保持 LINE 在前景。若按鈕無法辨識，請自行展開「⋮」。程式不移動或點擊滑鼠。
        """
        if arguments == ["--help"] || arguments == ["-h"] { print(usage); return 0 }
        let resumeTest = arguments == ["test-panel", "--cancel-current-panel"]
        let checkName = arguments == ["test-panel", "--check-name"]
        if arguments == ["save"] {
            do {
                let receipt = try LineDownload.run()
                print(String(decoding: try lineJSON(receipt), as: UTF8.self))
                return 0
            } catch {
                return emit(Outcome(status: (error as? ReadFailure)?.reason ?? "capture_unavailable"))
            }
        }
        if arguments == ["test-panel"] || resumeTest || checkName {
            var session: AXDownloadSession?
            let status: Outcome
            do {
                let live = try AXDownloadSession()
                session = live
                let result = try resumeTest ? live.cancelCurrentPanel() : live.run(testPanel: true, checkName: checkName)
                status = Outcome(status: result.status, controls: live.panelReport,
                                 actions: live.actions,
                                 messageCount: result.messageCount, skippedCount: result.skippedCount)
            } catch {
                status = Outcome(status: (error as? ReadFailure)?.reason ?? "capture_unavailable",
                                 controls: session?.panelReport, actions: session?.actions)
            }
            return emit(status)
        }
        let recovery = arguments.count == 3 && arguments[0] == "save" && arguments[1] == "--finish"
            && CaptureFile.isStagingName(arguments[2])
        let option = arguments.count == 2 ? SaveOption(rawValue: arguments[1]) : nil
        guard let first = arguments.first, let mode = CaptureMode(rawValue: first),
              arguments.count == 1 || arguments == ["inspect", "--wait-menu"] ||
              (mode == .save && option != nil) || recovery else {
            try? FileHandle.standardError.write(contentsOf: Data((usage + "\n").utf8))
            return 2
        }
        let outcome: Outcome
        do {
            if recovery {
                let file = try CaptureFile(resuming: arguments[2])
                outcome = try finish(file)
            } else {
                let ui = try LineAccessibility(prepareShortcut: prepareShortcut)
                if mode == .inspect {
                    outcome = inspect(ui, waitForMenu: arguments.count == 2)
                } else {
                    outcome = try capture(ui, mode: mode, option: option)
                }
            }
        } catch let failure as ReadFailure {
            outcome = Outcome(status: failure.reason)
        } catch {
            outcome = Outcome(status: "capture_unavailable")
        }
        return emit(outcome)
    }

    private static func emit(_ outcome: Outcome) -> Int32 {
        guard let data = try? lineJSON(outcome) else { return 1 }
        print(String(decoding: data, as: UTF8.self))
        return outcome.success ? 0 : 3
    }

    private static func finish(_ file: CaptureFile) throws -> Outcome {
        let deadline = ContinuousClock.now + Command.save.responseTimeout
        repeat {
            if let verified = try file.verify(minimumQuiet: .seconds(2)) {
                return Outcome(status: "saved", messageCount: verified.messages, skippedCount: verified.skipped)
            }
            Thread.sleep(forTimeInterval: 0.3)
        } while ContinuousClock.now < deadline
        return Outcome(status: "save_unconfirmed", recoveryToken: file.stagingName)
    }

    private static func capture(_ ui: LineAccessibility, mode: CaptureMode, option: SaveOption?) throws -> Outcome {
        let currentPanel = option == .navigate || option == .choose
        let destination = mode == .save ? try CaptureFile(staging: option != nil) : nil
        var flow = CaptureFlow(mode: mode, currentPanel: currentPanel, guided: option == .guided)
        var deadline = ContinuousClock.now + .seconds(option == .guided ? 300 : 150)
        var timeout = "manual_menu_required"
        var submitted = false
        var originalMenu: AXUIElement?
        var sheet: AXUIElement?
        var menu: Inspection?
        var last: Inspection?
        var actions: [String] = []
        var navigation: FolderStatus?
        func stopped(_ code: String) -> Outcome {
            Outcome(status: code, controls: last, navigation: navigation, menu: menu, actions: actions,
                    recoveryToken: submitted && code == "save_unconfirmed" ? destination?.stagingName : nil)
        }
        if option == .guided {
            guard let choice = ManualFolder(stagingName: destination?.stagingName) else { return stopped("unsafe_output") }
            try choice.showPrompt(guided: true)
        }
        if currentPanel, let destination {
            let initial = ui.observe(inspecting: false, file: destination.file, stagingName: destination.stagingName,
                                     panelPreflight: true)
            last = initial.report
            guard case .sheet = initial.view, let panel = initial.window,
                  initial.report.panelOwnedByLine == true, initial.report.nameFieldFocused == true
            else { return stopped("unexpected_panel") }
            sheet = panel
            if option == .choose {
                guard let choice = ManualFolder(stagingName: destination.stagingName) else {
                    return stopped("unsafe_output")
                }
                try choice.showPrompt(guided: false)
                try choice.waitForSelection(in: ui, original: initial, destination: destination)
            } else {
                while !AX.flag(ui.app, kAXFrontmostAttribute), ContinuousClock.now < deadline {
                    Thread.sleep(forTimeInterval: 0.25)
                }
                guard ContinuousClock.now < deadline else { return stopped("panel_not_frontmost") }
                var status = FolderStatus()
                do { try ui.selectFolder(initial, destination: destination, status: &status) }
                catch let failure as ReadFailure { navigation = status; return stopped(failure.reason) }
                navigation = status
            }
            deadline = ContinuousClock.now + .seconds(6)
            timeout = "folder_change_unconfirmed"
        }
        repeat {
            let observed = ui.observe(inspecting: false, file: destination?.file,
                                      stagingName: destination?.stagingName)
            last = observed.report
            if case .menu = observed.view {
                menu = observed.report
                if let originalMenu, !AX.same(originalMenu, observed.window) { return stopped("focus_changed") }
                originalMenu = observed.window
            }
            if case .sheet = observed.view {
                if let sheet, !AX.same(sheet, observed.window) { return stopped("focus_changed") }
                sheet = observed.window
            }
            switch flow.step(observed.view) {
            case let .stop(reason):
                return stopped(reason)
            case .chooseFolder:
                guard let destination, let choice = ManualFolder(stagingName: destination.stagingName),
                      option == .guided else { return stopped("unsafe_output") }
                try choice.waitForSelection(in: ui, original: observed, destination: destination)
                deadline = ContinuousClock.now + .seconds(6)
                timeout = "folder_change_unconfirmed"
            case .wait:
                if submitted, let verified = try destination?.verify(minimumQuiet: .seconds(2)) {
                    return Outcome(status: "saved", messageCount: verified.messages, skippedCount: verified.skipped)
                }
                Thread.sleep(forTimeInterval: 0.3)
            case let .act(command):
                do { try ui.perform(command, expected: observed, destination: destination) }
                catch let failure as ReadFailure { return stopped(failure.reason) }
                actions.append(command.rawValue)
                submitted = command == .save
                timeout = submitted ? "save_unconfirmed" : "panel_unconfirmed"
                deadline = ContinuousClock.now + command.responseTimeout
                Thread.sleep(forTimeInterval: 0.2)
            }
        } while ContinuousClock.now < deadline
        return stopped(timeout)
    }

    private static func inspect(_ ui: LineAccessibility, waitForMenu: Bool) -> Outcome {
        let deadline = ContinuousClock.now + .seconds(150)
        var last: Inspection?
        repeat {
            let observation = ui.observe(inspecting: true)
            if last == nil || observation.report.frontmost { last = observation.report }
            if !waitForMenu || observation.report.targets > 0 {
                return Outcome(status: "inspected", controls: observation.report,
                               menuBar: waitForMenu ? nil : ui.inspectMenuBar())
            }
            Thread.sleep(forTimeInterval: 0.35)
        } while ContinuousClock.now < deadline
        return Outcome(status: "menu_timeout", controls: last)
    }
}
