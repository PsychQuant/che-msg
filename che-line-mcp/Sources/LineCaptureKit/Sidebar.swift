import ApplicationServices
import Foundation
import LineChatKit

/// The inspection mode never requests row names, values or descriptions.
struct SidebarCapabilities: Encodable {
    var selectedRows = false
    var selectRows = false
    var selectChildren = false
    var rowPress = false
    var cellPress = false
    var rowSelect = false
    var cellSelect = false
    var focusable = false
    var rowPick = false
    var cellPick = false
    var rowActionCount = 0
    var cellActionCount = 0

    init(_ list: AXUIElement) {
        selectRows = AX.writable(list, kAXSelectedRowsAttribute)
        selectChildren = AX.writable(list, kAXSelectedChildrenAttribute)
        selectedRows = (AX.attribute(list, kAXSelectedRowsAttribute) as? [AXUIElement])?.count == 1
        var result: CFArray?
        guard AXUIElementCopyAttributeValues(list, kAXChildrenAttribute as CFString, 0, 1, &result) == .success,
              let row = (result as? [AXUIElement])?.first, AX.role(row) == kAXRowRole else { return }
        let rowActions = AX.actions(row)
        rowPress = rowActions.contains(kAXPressAction)
        rowPick = rowActions.contains(kAXPickAction)
        rowActionCount = rowActions.count
        rowSelect = AX.writable(row, kAXSelectedAttribute)
        focusable = AX.writable(row, kAXFocusedAttribute)
        guard let cell = AX.children(row).first, AX.role(cell) == kAXCellRole else { return }
        let actions = AX.actions(cell)
        cellPress = actions.contains(kAXPressAction)
        cellPick = actions.contains(kAXPickAction)
        cellActionCount = actions.count
        cellSelect = AX.writable(cell, kAXSelectedAttribute)
    }
}
