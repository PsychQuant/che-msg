import Foundation
import Testing
import LineLocalReader
@testable import LineBackgroundKit

struct MessagePaneTests {
    let nodes = [
        Outline("AXWindow", names: [], path: [0]),
        Outline("AXSplitGroup", names: [], path: [0, 2]),
        Outline("AXList", names: [], path: [0, 2, 1], count: 600),
        Outline("AXTextField", names: [], path: [0, 2, 2]),
        Outline("AXSplitGroup", names: [], path: [0, 2, 3]),
        Outline("AXList", names: [], path: [0, 2, 3, 0], count: 20),
        Outline("AXTextArea", names: [], path: [0, 2, 3, 2]),
    ]

    @Test func classifyFormatsWithoutUserData() throws {
        let samples = ["2026.12.16 星期三", "PrivateLabel, private body, 21:22", "private again, 09:30"].map {
            PanelSample(fields: ["cell_value": $0])
        }
        let report = PanelProfile(samples)
        #expect(report.layouts["date_separator"] == 1)
        #expect(report.layouts["clock_last"] == 2)
        #expect(report.layouts["comma_space"] == 2)
        let output = String(decoding: try JSONEncoder().encode(report), as: UTF8.self)
        for secret in ["PrivateLabel","private body","private again","21:22","2026.12.16"] {
            #expect(!output.contains(secret))
        }
    }

    @Test func countIncompleteRowsWithoutLosingTheirPosition() {
        let view = [PanelSample(fields: ["cell_value": "09:30 範例"]),
                    PanelSample(fields: [:], unavailable: true),
                    PanelSample(fields: [:]),
                    PanelSample(fields: ["cell_value": "09:31 合成"])]
        let report = PanelProfile(view)
        #expect(report.rows == 4)
        #expect(report.populated["cell_value"] == 2)
        #expect(report.unsupported == 1 && report.empty == 1)
        #expect(throws: ReadFailure("unsupported_row")) { try SyncEngine.candidates(view) }
    }

    @Test func staticTextAndCellLeavesOnly() {
        for role in ["AXStaticText", "AXCell"] {
            #expect(MessagePane.acceptsLeaf(role: role, childCount: 0))
            #expect(!MessagePane.acceptsLeaf(role: role, childCount: 1))
        }
        for role in ["AXTextField", "AXTextArea", "AXButton", "AXSecureTextField", "", "AXUnknown"] {
            #expect(!MessagePane.acceptsLeaf(role: role, childCount: 0))
        }
    }

    @Test func stopWhenTheBoundListIsReplaced() throws {
        let identity = PaneIdentity()
        let original = NSObject(), unrelated = NSObject()
        try identity.verify(original)
        try identity.verify(original)
        #expect(throws: ReadFailure("view_changed")) { try identity.verify(unrelated) }
        #expect(throws: ReadFailure("view_changed")) { try identity.verify(unrelated) }
        try identity.verify(original)
    }

    @Test func excludeContactListAndDraft() throws {
        #expect(try MessagePane.locate(nodes) == [0, 2, 3, 0])
        #expect(throws: ReadFailure("pane_missing")) {
            try MessagePane.locate(Array(nodes.dropLast()))
        }
        #expect(throws: ReadFailure("pane_ambiguous")) {
            try MessagePane.locate(nodes + [Outline("AXList", names: [], path: [0, 2, 3, 5])])
        }
        #expect(throws: ReadFailure("panel_open")) {
            try MessagePane.locate(nodes + [Outline("AXSheet", names: [], path: [0, 4])])
        }
    }
}
