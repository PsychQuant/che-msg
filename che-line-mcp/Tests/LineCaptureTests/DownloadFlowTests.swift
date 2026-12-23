import Testing
import Foundation
import LineLocalReader
@testable import LineCaptureKit
@testable import LineChatKit

struct DownloadFlowTests {
    private final class Fixture: DownloadSession {
        let menu = Surface.menu(Menu(items: [MenuItem(isSave: true, action: .press, focusable: true)]))
        let receipt = DownloadReceipt(status: "saved", messageCount: 2, skippedCount: 0)
        var surface = Surface.window(canOpen: true)
        var log = [DownloadAction]()
        var command: Surface?
        var hidden = false
        var allowHide = true
        var destination = true
        var replace = false
        var jumpOnClose = false
        var jumpOnRestore = false
        var restoreFailure = false
        var hideDropsWindow = false
        var loseFieldsOnHiddenEdit = false
        var active = false
        var activated = false
        var verificationCalls = 0
        var checks = 0
        func check() throws {
            checks += 1
            if active || activated { throw ReadFailure("line_activated") }
        }
        func observe() throws -> Surface { surface }
        func perform(_ action: DownloadAction) throws {
            if hideDropsWindow && hidden { throw ReadFailure("window_unconfirmed") }
            log.append(action)
            switch action {
            case .openMenu: surface = command ?? menu
            case .saveChat: surface = .sheet(Sheet(directoryVerified: destination))
            case .name:
                #expect(!hidden)
                if hidden && loseFieldsOnHiddenEdit { throw ReadFailure("panel_changed") }
                surface = .sheet(Sheet(directoryVerified: destination, nameMatched: true))
            case .save:
                #expect(hidden)
                surface = replace ? .conflict : .window(canOpen: true)
                activated = jumpOnClose
            case .cancel:
                #expect(hidden)
                surface = .window(canOpen: true)
            }
        }
        func protect() throws {
            guard allowHide else { throw ReadFailure("background_protection_unavailable") }
            hidden = true
        }
        func restore() throws {
            if hidden && jumpOnRestore { activated = true }
            hidden = false
            if restoreFailure { throw ReadFailure("visibility_unconfirmed") }
        }
        func verify() throws -> DownloadReceipt? {
            verificationCalls += 1
            return verificationCalls < 2 ? nil : receipt
        }
        func wait(_ seconds: TimeInterval) {}
    }

    // spectra-scenario: line-ax-export / Background save
    @Test func onlyPressTheExactControlsAndPublishOnce() throws {
        let ui = Fixture()
        #expect(try DownloadFlow.run(ui) == ui.receipt)
        #expect(ui.log == [.openMenu, .saveChat, .name, .save])
        #expect(ui.verificationCalls == 2 && !ui.hidden)
        #expect(ui.checks >= ui.log.count + 2)
    }

    @Test func finishTheFilenameWhileTheBackgroundPanelIsStillVisible() throws {
        let ui = Fixture()
        ui.loseFieldsOnHiddenEdit = true
        #expect(try DownloadFlow.run(ui) == ui.receipt)
        #expect(ui.log == [.openMenu, .saveChat, .name, .save])
        #expect(!ui.hidden)
    }

    @Test func neverSendKeysOrReuseAnExistingPanel() {
        for command in [MenuItem(isSave: true, focusable: true), MenuItem(isSave: true, action: .confirm),
                        MenuItem(isSave: true, enabled: false, action: .press)] {
            let ui = Fixture()
            ui.command = .menu(Menu(items: [command], focused: 0))
            #expect(throws: ReadFailure("press_required")) { try DownloadFlow.run(ui) }
            #expect(ui.log == [.openMenu])
        }
        let ui = Fixture()
        ui.surface = .sheet(Sheet(directoryVerified: true))
        #expect(throws: ReadFailure("unexpected_panel")) { try DownloadFlow.run(ui) }
        #expect(ui.log.isEmpty)
    }

    // spectra-scenario: line-ax-export / Detect activation while closing
    @Test func anyActivationInvalidatesSuccessEvenAfterRestoration() throws {
        var state = ActivationState()
        try state.observe(false)
        #expect(throws: ReadFailure("line_activated")) { try state.observe(true) }
        #expect(throws: ReadFailure("line_activated")) { try state.observe(false) }
        for onClose in [true, false] {
            let ui = Fixture()
            ui.jumpOnClose = onClose
            ui.jumpOnRestore = !onClose
            #expect(throws: ReadFailure("line_activated")) { try DownloadFlow.run(ui) }
            #expect(ui.log == [.openMenu, .saveChat, .name, .save])
            #expect(ui.verificationCalls == 2)
        }
    }

    @Test func hiddenAppCanOnlyKeepItsOriginalVerifiedPanel() {
        #expect(PanelBinding.valid(listStillAvailable: false, hidden: true, originalPanel: true,
                                   sameControls: true))
        #expect(!PanelBinding.valid(listStillAvailable: false, hidden: false, originalPanel: true,
                                    sameControls: true))
        #expect(!PanelBinding.valid(listStillAvailable: false, hidden: true, originalPanel: false,
                                    sameControls: true))
        #expect(!PanelBinding.valid(listStillAvailable: false, hidden: true, originalPanel: true,
                                    sameControls: false))
    }

    @Test func hiddenControlsNeedDirectEvidenceWhenTheTreeIsEmpty() {
        #expect(PanelBinding.useDirectControls(hidden: true, treeEmpty: true, originalSheet: true,
                                               fieldsVerified: true, panelClosing: false))
        for n in 0...4 {
            #expect(!PanelBinding.useDirectControls(hidden: n != 0, treeEmpty: n != 1, originalSheet: n != 2,
                                                   fieldsVerified: n != 3, panelClosing: n == 4))
        }
    }

    @Test func retainTheFirstControlFailureWhenVisibilityAlsoFails() {
        let ui = Fixture()
        ui.hideDropsWindow = true
        ui.restoreFailure = true
        #expect(throws: ReadFailure("window_unconfirmed")) { try DownloadFlow.run(ui, testPanel: true) }
        #expect(!ui.hidden && !ui.log.contains(.save))
    }

    @Test func neverStartInForegroundOrSubmitWithoutProtection() {
        let ui = Fixture()
        ui.active = true
        #expect(throws: ReadFailure("line_activated")) { try DownloadFlow.run(ui) }
        #expect(ui.log.isEmpty)
        let blocked = Fixture()
        blocked.allowHide = false
        #expect(throws: ReadFailure("background_protection_unavailable")) { try DownloadFlow.run(blocked) }
        #expect(!blocked.log.contains(.save))
    }

    // spectra-scenario: line-ax-export / Cancel unsafe panels
    @Test func cancelOnlyTheVerifiedDialog() throws {
        let unknown = Fixture()
        unknown.destination = false
        #expect(throws: ReadFailure("destination_unconfirmed")) { try DownloadFlow.run(unknown) }
        #expect(unknown.log == [.openMenu, .saveChat, .cancel])
        let conflict = Fixture()
        conflict.replace = true
        #expect(throws: ReadFailure("replacement_refused")) { try DownloadFlow.run(conflict) }
        #expect(conflict.log == [.openMenu, .saveChat, .name, .save, .cancel])
        #expect(conflict.verificationCalls == 0)
        let dry = Fixture()
        #expect(try DownloadFlow.run(dry, testPanel: true).status == "panel_cancelled")
        #expect(dry.log == [.openMenu, .saveChat, .cancel] && !dry.hidden)
        #expect(dry.verificationCalls == 0)
        let name = Fixture()
        #expect(try DownloadFlow.run(name, testPanel: true, checkName: true).status == "name_verified_and_cancelled")
        #expect(name.log == [.openMenu, .saveChat, .name, .cancel] && name.verificationCalls == 0)
    }
}
