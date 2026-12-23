import Foundation
import Testing
@testable import LineCaptureKit

struct CaptureTests {
    let save = MenuItem(isSave: true, action: .press)
    let plain = MenuItem()
    let sheet = Surface.sheet(Sheet(directoryVerified: true))

    @Test func commandMustBeExact() {
        #expect(LineAccessibility.isSaveTitle("儲存聊天"))
        #expect(LineAccessibility.isSaveTitle("Save chat history…"))
        for other in ["刪除聊天", "May I save chat?", "儲存聊天並離開", "儲存", ""] {
            #expect(!LineAccessibility.isSaveTitle(other))
        }
        var flow = CaptureFlow(mode: .panel)
        let entry = MenuItem(isSave: true, focusable: true)
        #expect(flow.step(.menu(Menu(items: [entry]))) == .act(.focus))
        #expect(flow.step(.menu(Menu(items: [entry], focused: 0))) == .act(.space))
        let report = Outcome(status: "inspected", controls: Inspection())
        #expect(report.success)
    }

    @Test func excludeWindowAndRecentLists() {
        for title in ["視窗", "最近使用的項目", "Window", "Help", "好友", "個人檔案"] {
            #expect(!LineAccessibility.commandMenu(title))
        }
        for title in ["檔案", "聊天", "File", "Chat", "トーク"] {
            #expect(LineAccessibility.commandMenu(title))
        }
    }

    @Test func discloseOnlyKnownActionKinds() throws {
        var report = Inspection()
        report.recordActions(["AXSetFocus", "AXPress", "private-room-do-not-print"])
        #expect(report.press)
        #expect(report.otherActions == 2)
        #expect(report.additionalActions == ["focus", "unknown"])
        let encoded = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        #expect(!encoded.contains("private-room-do-not-print"))
        report.recordActions(["SetFocus"])
        #expect(!report.press && report.additionalActions == ["focus"])
        report.recordActions(["AXPick", "AXConfirm"])
        #expect(report.pick && report.confirm && report.otherActions == 0)
    }

    @Test func inspectionNeverActs() {
        for view in [Surface.window(canOpen: true), .menu(Menu(items: [save])), sheet, .conflict] {
            var flow = CaptureFlow(mode: .inspect)
            #expect(flow.step(view) == .stop("inspected"))
        }
    }

    // spectra-scenario: line-ax-export / Refuse ambiguous targets
    // spectra-scenario: line-ax-export / Refuse ambiguous targets / Duplicate save commands
    @Test func rejectAmbiguousOrUnavailableCommand() {
        let duplicates = ["儲存聊天", "儲存聊天"].map {
            MenuItem(isSave: LineAccessibility.isSaveTitle($0), action: .press)
        }
        for items in [duplicates, [plain], [MenuItem(isSave: true, enabled: false, action: .press)]] {
            var flow = CaptureFlow(mode: .panel)
            #expect(flow.step(.menu(Menu(items: items))) == .stop("ambiguous_command"))
        }
    }

    // spectra-scenario: line-ax-export / Stop before unverified activation
    // spectra-scenario: line-ax-export / Stop before unverified activation / Focus moved to composer
    @Test func lostFocusAfterOneKey() {
        let items = [plain, MenuItem(isSave: true)]
        for changed in [Surface.window(canOpen: true), .background, .menu(Menu(items: items)), .unknown] {
            var flow = CaptureFlow(mode: .panel)
            #expect(flow.step(.menu(Menu(items: items, focused: 0))) == .act(.down))
            #expect(flow.step(changed) == .stop("focus_changed"))
        }
    }

    @Test func doNotResumeAfterLeavingTheSelectedWindow() {
        var flow = CaptureFlow(mode: .save)
        #expect(flow.step(.background) == .wait)
        #expect(flow.step(.window(canOpen: false)) == .wait)
        #expect(flow.step(.background) == .stop("focus_changed"))
    }

    @Test func useOnlyVerifiedFocus() {
        let items = [plain, MenuItem(isSave: true)]
        var flow = CaptureFlow(mode: .panel)
        #expect(flow.step(.menu(Menu(items: items))) == .stop("manual_command_required"))
        var ok = CaptureFlow(mode: .panel)
        #expect(ok.step(.menu(Menu(items: items, focused: 0))) == .act(.down))
        #expect(ok.step(.menu(Menu(items: items, focused: 1))) == .act(.space))
        #expect(ok.step(sheet) == .stop("panel_ready"))
        var unchanged = CaptureFlow(mode: .panel)
        let first = Surface.menu(Menu(items: items, focused: 0))
        #expect(unchanged.step(first) == .act(.down))
        #expect(unchanged.step(first) == .stop("focus_changed"))
    }

    @Test func requireFullLocalDirectoryEvidence() {
        let target = URL(fileURLWithPath: "/private/tmp/exports", isDirectory: true)
        var location = PanelLocation()
        for other in ["exports", "https://example.com/private/tmp/exports", "file://remote/private/tmp/exports"] {
            location.add(other)
        }
        #expect(!location.confirms(target))
        location.add("file:///private/tmp/exports/")
        location.add(target)
        #expect(location.confirms(target))
        location.add(URL(fileURLWithPath: "/private/tmp/unrelated/exports"))
        #expect(!location.confirms(target))
    }

    @Test func waitForTheLocationMenuOfANewSheetWithoutPressingAgain() throws {
        var polls = 0
        let menu = try PanelLocation.loadedMenu(wait: { polls += 1 }, read: {
            polls < 4 ? [] : ["new"]
        })
        #expect(menu == "new" && polls == 4)
        polls = 0
        let ambiguous = try PanelLocation.loadedMenu(wait: { polls += 1 }, read: { ["A", "B"] })
        #expect(ambiguous == nil && polls == 1)
        polls = 0
        let missing = try PanelLocation.loadedMenu(wait: { polls += 1 }, read: { [String]() })
        #expect(missing == nil && polls <= 20)
    }

    @Test func retainedMenuAfterSuccessfulCancelStillVerifiesTheSameSelection() {
        #expect(!PanelLocation.verifiedAfterDismissal(matches: true, sameSelection: true, retainedMenuMatches: false))
        #expect(PanelLocation.verifiedAfterDismissal(matches: true, sameSelection: true, retainedMenuMatches: true))
        #expect(PanelLocation.verifiedAfterDismissal(matches: true, sameSelection: true, retainedMenuMatches: nil))
        #expect(!PanelLocation.verifiedAfterDismissal(matches: false, sameSelection: true, retainedMenuMatches: nil))
        #expect(!PanelLocation.verifiedAfterDismissal(matches: true, sameSelection: false, retainedMenuMatches: true))
    }

    @Test func requireAnUninterruptedDownloadsAncestry() {
        #expect(PanelLocation.checkedLocation(names: ["下載項目", "tester", "使用者"], home: "tester"))
        #expect(PanelLocation.checkedLocation(names: ["Downloads", "tester", "Users"], home: "tester"))
        for names in [["下載項目"], ["Downloads", "Desktop", "tester"],
                      ["下載項目", "tester", "其他資料夾"], ["Downloads", "not-tester", "Users"],
                      ["下載項目備份", "tester", "使用者"]] {
            #expect(!PanelLocation.checkedLocation(names: names, home: "tester"))
        }
    }

    @Test func onlyAConsistentDownloadsDestinationIsEligible() {
        let folder = URL(fileURLWithPath: "/Users/test/Downloads", isDirectory: true)
        var location = PanelLocation()
        #expect(!location.confirmsDownloads(folder, displayed: "Projects"))
        #expect(!location.confirmsDownloads(folder, displayed: nil))
        location.add("/Users/test/Downloads")
        #expect(location.confirmsDownloads(folder, displayed: "下載項目"))
        #expect(location.confirmsDownloads(folder, displayed: "Downloads"))
        #expect(!location.confirmsDownloads(folder, displayed: "Other"))
        location.add("file:///Users/test/Desktop/Downloads")
        #expect(!location.confirmsDownloads(folder, displayed: "下載項目"))
        var remote = PanelLocation()
        remote.add("file://remote/Users/test/Downloads")
        #expect(!remote.confirmsDownloads(folder, displayed: "Downloads"))
    }

    @Test func stagingProofIsSpecificToThisRun() {
        let token = "LINE-" + UUID().uuidString
        let directory = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(token)
        var location = PanelLocation()
        #expect(!location.confirms(directory, displayed: token))
        #expect(!location.confirms(directory, stagingName: token, displayed: "exports"))
        #expect(location.confirms(directory, stagingName: token, displayed: token))
        location.add(URL(fileURLWithPath: "/private/tmp/other").appendingPathComponent(token))
        #expect(!location.confirms(directory, stagingName: token, displayed: token))
    }

    @Test func matchingAParentCannotCarryOverToAnotherWindow() {
        var status = FolderStatus()
        status.attached = true
        status.focusedField = true
        status.matchedLabel = true
        status.confirm = true
        status.beginScan()
        #expect(!status.attached && !status.focusedField && !status.matchedLabel && !status.confirm)
    }

    @Test func allowTimeForDelayedWriteWithoutRepeatingSave() {
        let observedWriteDelay = Duration.seconds(17)
        #expect(Command.save.responseTimeout > observedWriteDelay + .seconds(1))
        #expect(Command.space.responseTimeout < observedWriteDelay)
        var flow = CaptureFlow(mode: .save, currentPanel: true)
        #expect(flow.step(sheet) == .act(.name))
        #expect(flow.step(.sheet(Sheet(directoryVerified: true, nameMatched: true))) == .act(.save))
        for _ in 0...17 { #expect(flow.step(.background) == .wait) }
    }

    @Test func guidedSaveRequiresOneVerifiedMenuAndOneFolder() {
        let entries = [plain, MenuItem(isSave: true, focusable: true)]
        let first = Surface.menu(Menu(items: entries, focused: 0))
        let chosen = Surface.menu(Menu(items: entries, focused: 1))
        let wrong = Surface.sheet(Sheet(directoryVerified: false))
        var flow = CaptureFlow(mode: .save, guided: true)
        #expect(flow.step(first) == .act(.focus))
        #expect(flow.step(chosen) == .act(.space))
        #expect(flow.step(.unknown) == .wait)
        #expect(flow.step(wrong) == .chooseFolder)
        #expect(flow.step(sheet) == .act(.name))
        #expect(flow.step(.sheet(Sheet(directoryVerified: true, nameMatched: true))) == .act(.save))
        var unexpected = CaptureFlow(mode: .save, guided: true)
        #expect(unexpected.step(sheet) == .stop("unexpected_panel"))
        var lost = CaptureFlow(mode: .save, guided: true)
        #expect(lost.step(chosen) == .act(.space))
        #expect(lost.step(wrong) == .chooseFolder)
        #expect(lost.step(wrong) == .stop("manual_destination_required"))
    }

    @Test func userChosenFolderRequiresThisExportAndItsOriginalPanel() throws {
        let token = "LINE-" + UUID().uuidString
        let session = try #require(ManualFolder(stagingName: token))
        #expect(session.hint == "~/Library/Application Support/che-line-mcp/exports/" + token)
        #expect(ManualFolder(stagingName: "exports") == nil)
        #expect(ManualFolder(stagingName: "LINE-../private") == nil)
        #expect(ManualFolder(stagingName: nil) == nil)
        #expect(session.check(displayed: "exports", frontmost: true, original: true) == .waiting)
        #expect(session.check(displayed: token, frontmost: false, original: true) == .waiting)
        #expect(session.check(displayed: token, frontmost: true, original: false) == .wrongPanel)
        #expect(session.check(displayed: token, frontmost: true, original: true) == .ready)
    }

    @Test func navigationNeedsSpecificPromptAndVerifiedFocus() {
        for label in ["前往檔案夾：", "Go to the folder:", "NSNavGoToFolderTextField"] {
            #expect(FolderPrompt(attached: true, owned: true, focused: true, unique: true, editable: true,
                                 labels: [label]).allowed)
        }
        for index in 0...5 {
            let candidate = FolderPrompt(attached: index != 0, owned: index != 1, focused: index != 2,
                                         unique: index != 3, editable: index != 4,
                                         labels: [index == 5 ? "搜尋" : "Go to Folder"])
            #expect(!candidate.allowed)
        }
    }

    // spectra-scenario: line-ax-export / Resume a verified save panel
    // spectra-scenario: line-ax-export / Resume a verified save panel / Wrong destination
    @Test func resumingIsLimitedToVerifiedSavePanels() {
        var direct = CaptureFlow(mode: .save)
        #expect(direct.step(sheet) == .stop("unexpected_panel"))
        for invalid in [Surface.menu(Menu(items: [save])), .window(canOpen: true), .unknown, .background] {
            var resume = CaptureFlow(mode: .save, currentPanel: true)
            #expect(resume.step(invalid) == .stop("unexpected_panel"))
        }
        var resume = CaptureFlow(mode: .save, currentPanel: true)
        #expect(resume.step(sheet) == .act(.name))
        #expect(resume.step(.sheet(Sheet(directoryVerified: true, nameMatched: true))) == .act(.save))
        var unverified = CaptureFlow(mode: .save, currentPanel: true)
        #expect(unverified.step(.sheet(Sheet(directoryVerified: false))) == .stop("manual_destination_required"))
    }

    // spectra-scenario: line-ax-export / Wait for a delayed panel
    // spectra-scenario: line-ax-export / Wait for a delayed panel / Delayed foreground attribute
    @Test func panelTransitionWithTemporarilyUnavailableAX() throws {
        let unavailable = try #require(LineAccessibility.unavailableSurface(frontmost: nil))
        #expect(unavailable == .unknown)
        #expect(LineAccessibility.unavailableSurface(frontmost: true) == nil)
        #expect(LineAccessibility.unavailableSurface(frontmost: false) == .background)
        for mode in [CaptureMode.panel, .save] {
            var flow = CaptureFlow(mode: mode)
            let items = [plain, MenuItem(isSave: true, focusable: true)]
            #expect(flow.step(.menu(Menu(items: items, focused: 0))) == .act(.focus))
            #expect(flow.step(.menu(Menu(items: items, focused: 1))) == .act(.space))
            for _ in 0..<5 {
                #expect(flow.step(unavailable) == .wait)
            }
            #expect(flow.step(sheet) == (mode == .panel ? .stop("panel_ready") : .act(.name)))
        }
        var lost = CaptureFlow(mode: .save)
        #expect(lost.step(.menu(Menu(items: [save]))) == .act(.press))
        #expect(lost.step(.background) == .stop("focus_changed"))
    }

    @Test func noRepeatedActionAndNoWritingInPanelMode() {
        var flow = CaptureFlow(mode: .panel)
        #expect(flow.step(.window(canOpen: false)) == .wait)
        #expect(flow.step(.window(canOpen: true)) == .act(.openMenu))
        let menu = Surface.menu(Menu(items: [plain, save]))
        #expect(flow.step(menu) == .act(.press))
        #expect(flow.step(menu) == .wait)
        #expect(flow.step(sheet) == .stop("panel_ready"))
        var unrelated = CaptureFlow(mode: .save)
        #expect(unrelated.step(sheet) == .stop("unexpected_panel"))
    }

    // spectra-scenario: line-ax-export / Verify the destination
    // spectra-scenario: line-ax-export / Verify the destination / Missing path evidence
    @Test func requireProofBeforeNamingOrSaving() {
        var missing = CaptureFlow(mode: .save)
        let menu = Surface.menu(Menu(items: [save]))
        #expect(missing.step(menu) == .act(.press))
        #expect(missing.step(.sheet(Sheet(directoryVerified: false))) == .stop("manual_destination_required"))
        var conflict = CaptureFlow(mode: .save)
        #expect(conflict.step(menu) == .act(.press))
        #expect(conflict.step(sheet) == .act(.name))
        #expect(conflict.step(.conflict) == .stop("replacement_refused"))
        var normal = CaptureFlow(mode: .save)
        #expect(normal.step(menu) == .act(.press))
        #expect(normal.step(sheet) == .act(.name))
        #expect(normal.step(.sheet(Sheet(directoryVerified: true, nameMatched: true))) == .act(.save))
        #expect(normal.step(.conflict) == .stop("replacement_refused"))
    }
}
