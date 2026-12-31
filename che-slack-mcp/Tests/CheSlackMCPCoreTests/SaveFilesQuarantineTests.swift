import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-files, "Quarantine of saved files".
@Suite("save_files quarantine", .timeLimit(.minutes(1)))
struct SaveFilesQuarantineTests {
    static func transport() -> FilesTransport {
        FilesTransport([FilesFake.uploaded("F1", channels: ["C01"]), FilesFake.canvas("F2")],
                       ["F1": FilesTransport.body("abc"), "F2": FilesTransport.body("one", type: "text/html")])
    }

    static func type(_ output: TemporaryDirectory, _ path: String) throws -> String? {
        let url = output.url.appendingPathComponent(path)
        try #require(getxattr(url.path, "com.apple.quarantine", nil, 0, 0, XATTR_NOFOLLOW) > 0, "\(path) has no attribute")
        return try url.resourceValues(forKeys: [.quarantinePropertiesKey]).quarantineProperties?["LSQuarantineType"] as? String
    }

    // spectra-scenario: slack-files / A saved file is quarantined / uploaded file and canvas
    @Test("spec: an uploaded file and a canvas are quarantined, also a canvas that replaces an earlier copy")
    func marked() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = Self.transport()
        _ = try await SaveFiles.run(transport, output)
        for path in ["T01/C01/files/a-F1.png", "T01/C01/files/Plan-F2.html"] {
            #expect(try Self.type(output, path) == "LSQuarantineTypeInstantMessageAttachment")
        }

        transport.set("F2", FilesTransport.body("two", type: "text/html"))
        #expect(try await SaveFiles.run(transport, output).status("F2") == "saved")
        #expect(try Self.type(output, "T01/C01/files/Plan-F2.html") == "LSQuarantineTypeInstantMessageAttachment")
    }

    @Test("a file that cannot be marked is not saved and is reported; the others are saved, and an earlier copy stays")
    func markingFails() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let transport = Self.transport()
        let refuse: @Sendable (URL) throws -> Void = { file in
            guard try Data(contentsOf: file) == Data("abc".utf8) || Data(contentsOf: file) == Data("two".utf8) else { return }
            throw CocoaError(.fileWriteUnknown)
        }
        let first = try SaveAnswer(try await SaveFiles.result(transport, output, markQuarantined: refuse))
        #expect(first.status("F1") == "failed")
        #expect(first.reason("F1").contains("quarantine"))
        #expect(first.status("F2") == "saved")
        #expect(output.listing().filter { $0.hasPrefix("T01/C01/files/") } == ["T01/C01/files/Plan-F2.html"])

        transport.set("F2", FilesTransport.body("two", type: "text/html"))
        let second = try SaveAnswer(try await SaveFiles.result(transport, output, markQuarantined: refuse))
        #expect(second.status("F2") == "failed")
        #expect(try output.read("T01/C01/files/Plan-F2.html") == "one")
    }
}
