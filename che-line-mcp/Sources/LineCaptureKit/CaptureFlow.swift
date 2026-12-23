import Foundation

package enum CaptureMode: String { case inspect, panel, save }
enum Command: String, Equatable {
    case openMenu, press, pick, confirm, focus, down, space, name, save
    var responseTimeout: Duration { self == .save ? .seconds(120) : .seconds(6) }
}
struct MenuItem: Equatable {
    var isSave = false
    var enabled = true
    var action: Command? = nil
    var focusable = false
}
struct Menu: Equatable {
    var items: [MenuItem]
    var focused: Int? = nil
}
struct Sheet: Equatable {
    var directoryVerified: Bool
    var nameMatched: Bool = false
    var canSave: Bool = true
}
enum Surface: Equatable {
    case background, window(canOpen: Bool), menu(Menu), sheet(Sheet), conflict, unknown
}
enum Decision: Equatable {
    case wait, chooseFolder, act(Command), stop(String)
}

struct CaptureFlow {
    let mode: CaptureMode
    private enum Phase {
        case initial, resuming, opening, navigating([MenuItem], Int), waitingForSheet, naming, saving
    }
    private var phase = Phase.initial
    private var waitingForUserMenu = false
    private var offerSelection: Bool

    init(mode: CaptureMode, currentPanel: Bool = false, guided: Bool = false) {
        self.mode = mode
        offerSelection = mode == .save && guided && !currentPanel
        if currentPanel && mode == .save { phase = .resuming }
    }

    mutating func step(_ view: Surface) -> Decision {
        if mode == .inspect { return .stop("inspected") }
        if view == .conflict { return .stop("replacement_refused") }
        switch phase {
        case .initial:
            switch view {
            case .window(canOpen: true):
                phase = .opening
                return .act(.openMenu)
            case .window(canOpen: false):
                waitingForUserMenu = true
                return .wait
            case let .menu(menu): return select(menu)
            case .sheet: return .stop("unexpected_panel")
            default: return waitingForUserMenu ? .stop("focus_changed") : .wait
            }
        case .opening:
            switch view {
            case let .menu(menu): return select(menu)
            case .window: return .wait
            default: return .stop("focus_changed")
            }
        case let .navigating(items, expected):
            guard case let .menu(menu) = view, menu.items == items, menu.focused == expected
            else { return .stop("focus_changed") }
            return select(menu)
        case .resuming:
            guard case .sheet = view else { return .stop("unexpected_panel") }
            fallthrough
        case .waitingForSheet:
            if case let .sheet(sheet) = view {
                guard mode == .save else { return .stop("panel_ready") }
                if !sheet.directoryVerified, offerSelection {
                    offerSelection = false
                    phase = .resuming
                    return .chooseFolder
                }
                guard sheet.directoryVerified else { return .stop("manual_destination_required") }
                phase = .naming
                return .act(.name)
            }
            return view == .background ? .stop("focus_changed") : .wait
        case .naming:
            guard case let .sheet(sheet) = view, sheet.directoryVerified, sheet.nameMatched,
                  sheet.canSave else { return .stop("destination_unconfirmed") }
            phase = .saving
            return .act(.save)
        case .saving:
            return .wait
        }
    }

    private mutating func select(_ menu: Menu) -> Decision {
        let targets = menu.items.indices.filter { menu.items[$0].isSave }
        guard targets.count == 1, let index = targets.first, menu.items[index].enabled
        else { return .stop("ambiguous_command") }
        let item = menu.items[index]
        if let action = item.action, [.press, .confirm, .pick].contains(action) {
            phase = .waitingForSheet
            return .act(action)
        }
        if menu.focused == index {
            phase = .waitingForSheet
            return .act(.space)
        }
        if item.focusable {
            phase = .navigating(menu.items, index)
            return .act(.focus)
        }
        guard let focused = menu.focused, focused >= 0, focused < index,
              menu.items[focused + 1].enabled else { return .stop("manual_command_required") }
        phase = .navigating(menu.items, focused + 1)
        return .act(.down)
    }
}
