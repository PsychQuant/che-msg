import Foundation
import Testing
@testable import InstagramArchiveCore

@Suite struct SubprocessTests {
    // spectra-scenario: instagram-archive / A call to safari-browser / a call that does not end
    @Test(arguments: [
        ("ignores the signal", "trap '' TERM; for i in 1 2 3 4 5 6 7 8 9 10 11 12; do sleep 1; done"),
        ("its own child keeps the pipes open", "sleep 12 & exit 0"),
        ("only waits", "sleep 12"),
    ])
    func `The time limit holds`(what: String, script: String) {
        let start = Date()
        #expect(throws: (any Error).self) {
            try Subprocess.run(URL(filePath: "/bin/bash"), ["-c", script], timeout: 1)
        }
        #expect(Date().timeIntervalSince(start) < 8)
    }

    @Test func `A program that ignores the signal is ended`() throws {
        let scratch = try ScratchDirectory()
        let file = scratch.url.path + "/pid"
        #expect(throws: Subprocess.TimedOut.self) {
            try Subprocess.run(
                URL(filePath: "/bin/bash"), ["-c", "trap '' TERM; echo $$ > '\(file)'; for i in 1 2 3 4 5 6 7 8 9; do sleep 1; done"],
                timeout: 1)
        }
        let number = try #require(pid_t(try String(contentsOfFile: file, encoding: .utf8).trimmingCharacters(in: .newlines)))
        // Signal 0 only asks whether the process is there. The end of a killed one takes a moment.
        for _ in 0..<20 where kill(number, 0) == 0 { Thread.sleep(forTimeInterval: 0.1) }
        #expect(kill(number, 0) == -1)
    }

    @Test func `Output on both pipes is given whole`() throws {
        let script = "for i in $(seq 1 20000); do echo out$i; echo err$i >&2; done; exit 7"
        let result = try Subprocess.run(URL(filePath: "/bin/bash"), ["-c", script], timeout: 60)
        #expect(result.code == 7)
        #expect(result.output.hasSuffix("out20000"))
        #expect(result.output.split(separator: "\n").count == 20000)
        #expect(result.errors.split(separator: "\n").count == 20000)
    }
}
