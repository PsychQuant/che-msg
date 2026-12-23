import Foundation
import Testing
@testable import LineBackgroundKit

struct InspectionTests {
    @Test func distinguishStaleElementsAndDoNotPrintCustomRoleNames() throws {
        var profile = RowDiagnostics()
        profile.countRole("AXRow", error: .success)
        profile.countRole("PrivateRole", error: .success)
        profile.countRole("PrivateRole", error: .invalidUIElement)
        profile.countRole("", error: .cannotComplete)
        #expect(profile.roleCounts == ["AXRow": 1, "other": 1, "invalid_element": 1, "unavailable": 1])
        #expect(!String(decoding: try JSONEncoder().encode(profile), as: UTF8.self).contains("PrivateRole"))
    }

    @Test func boundedInspectionIncludesMiddleRowsOnlyInDetailMode() {
        #expect(PassiveLINE.sampleIndices(role: "AXList", count: 38, detail: true) == Array(0..<38))
        #expect(PassiveLINE.sampleIndices(role: "AXList", count: 38, detail: false) == [0, 37])
        #expect(PassiveLINE.sampleIndices(role: "AXList", count: 592, detail: true) == [0, 591])
        #expect(PassiveLINE.sampleIndices(role: "AXList", count: 0, detail: true).isEmpty)
    }

    // spectra-scenario: line-background-export / Inspect structure without content
    // spectra-scenario: line-background-export / Inspect structure without content / Redact custom roles
    @Test func keepOnlyReviewedStructuralNames() throws {
        let nodes = [Outline("SecretLabel", names: ["AXValue", "PrivateField"]),
                     Outline("AXTextArea", names: ["AXValue", "AXTitle"])]
        let bytes = try JSONEncoder().encode(nodes)
        let json = String(decoding: bytes, as: UTF8.self)
        #expect(!json.contains("SecretLabel"))
        #expect(!json.contains("PrivateField"))
        #expect(nodes.first?.role == "other")
        #expect(nodes.last?.role == "AXTextArea")
        #expect(nodes.first?.attributes == ["AXValue"])
    }
}
