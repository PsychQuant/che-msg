import XCTest

/// How the built executables end (PsychQuant/che-msg#57): with `_exit`, so that no C++ static destructor runs
/// while TDLibKit's receive thread, which never stops, is inside `td_receive`.
///
/// The crash cannot be provoked, so these tests look at what `_exit` skips: a small library loaded into the
/// process registers an `atexit` function, as a static destructor is registered, which reports on standard error
/// when it runs. HOME is a scratch directory, and no case opens TDLib.
final class ProcessExitTests: XCTestCase {
    private static let probeLine = "probe: atexit functions ran"

    private struct Outcome {
        let reason: Process.TerminationReason
        let status: Int32
        let stdout: String
        let stderr: String
        var ranExitFunctions: Bool { stderr.contains(ProcessExitTests.probeLine) }
    }

    private var scratch: URL!
    private var probe: URL!

    override func setUpWithError() throws {
        scratch = FileManager.default.temporaryDirectory.appendingPathComponent("process-exit-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: scratch, withIntermediateDirectories: true)
        let directory: URL = scratch
        addTeardownBlock { try? FileManager.default.removeItem(at: directory) }

        let source = scratch.appendingPathComponent("probe.c")
        try """
        #include <stdlib.h>
        #include <unistd.h>
        static void report(void) { write(2, "\(Self.probeLine)\\n", \(Self.probeLine.utf8.count + 1)); }
        __attribute__((constructor)) static void load(void) { atexit(report); }
        """.write(to: source, atomically: true, encoding: .utf8)
        probe = scratch.appendingPathComponent("probe.dylib")
        let compiler = Process()
        compiler.executableURL = URL(fileURLWithPath: "/usr/bin/clang")
        compiler.arguments = ["-dynamiclib", "-o", probe.path, source.path]
        try compiler.run()
        compiler.waitUntilExit()
        XCTAssertEqual(compiler.terminationStatus, 0, "the probe did not compile")
    }

    /// Runs the executable `name` of this build with the probe loaded, a scratch HOME and no Telegram variable.
    /// `input` is all of its standard input; nil means that standard input is closed.
    private func run(_ name: String, _ arguments: [String] = [], input: String? = "") throws -> Outcome {
        let build = Bundle(for: type(of: self)).bundleURL.resolvingSymlinksInPath().deletingLastPathComponent()
        let binary = build.appendingPathComponent(name)
        guard FileManager.default.isExecutableFile(atPath: binary.path) else {
            throw XCTSkip("\(name) is not built")
        }
        let files = ["in", "out", "err"].map { scratch.appendingPathComponent($0) }
        try (input ?? "").write(to: files[0], atomically: true, encoding: .utf8)
        for file in files.dropFirst() { try Data().write(to: file) }

        // Through a shell, because `Process` cannot close standard input; the shell itself drops DYLD_ variables.
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/sh")
        process.arguments = ["-c", #"probe=$1; shift; DYLD_INSERT_LIBRARIES="$probe" exec "$0" "$@""#
                                + (input == nil ? " <&-" : ""), binary.path, probe.path] + arguments
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.contains("TELEGRAM") }
        environment["HOME"] = scratch.path
        environment["CFFIXED_USER_HOME"] = scratch.path
        process.environment = environment
        process.standardInput = try FileHandle(forReadingFrom: files[0])
        process.standardOutput = try FileHandle(forWritingTo: files[1])
        process.standardError = try FileHandle(forWritingTo: files[2])
        try process.run()
        let deadline = Date().addingTimeInterval(20)
        while process.isRunning && Date() < deadline { usleep(20_000) }
        if process.isRunning {
            process.terminate()
            XCTFail("\(name) did not exit within 20 s")
        }
        process.waitUntilExit()
        return Outcome(reason: process.terminationReason, status: process.terminationStatus,
                       stdout: try String(contentsOf: files[1], encoding: .utf8),
                       stderr: try String(contentsOf: files[2], encoding: .utf8))
    }

    /// `--version` never opens TDLib and leaves with `exit`: the probe reports there, so its silence elsewhere
    /// means something.
    func testTheProbeReportsAnOrdinaryExit() throws {
        let version = try run("CheTelegramAllMCP", ["--version"])
        XCTAssertEqual(version.status, 0)
        XCTAssertTrue(version.ranExitFunctions, version.stderr)
    }

    // spectra-scenario: telegram-tdlib-lifecycle / The server ends without exit functions / how the server ends
    func testTheServerEndsWithoutExitFunctions() throws {
        let input = [ScriptedMessages.initialize(id: 1), ScriptedMessages.initialized, ScriptedMessages.toolsList(id: 2)]
            .map { $0 + "\n" }.joined()
        let answered = try run("CheTelegramAllMCP", input: input)
        XCTAssertEqual(answered.reason, .exit)
        XCTAssertEqual(answered.status, 0, answered.stderr)
        XCTAssertFalse(answered.ranExitFunctions)
        let ids = try answered.stdout.split(separator: "\n").map { line in
            try XCTUnwrap(JSONSerialization.jsonObject(with: Data(line.utf8)) as? [String: Any])["id"] as? Int
        }
        XCTAssertEqual(ids.compactMap { $0 }.sorted(), [1, 2], "every answer is whole and on standard output")

        let failed = try run("CheTelegramAllMCP", input: nil)
        XCTAssertEqual(failed.reason, .exit)
        XCTAssertEqual(failed.status, 1)
        XCTAssertTrue(failed.stderr.contains("Error: "), failed.stderr)
        XCTAssertFalse(failed.ranExitFunctions)
    }

    // spectra-scenario: telegram-all-cli / A command ends without exit functions / how a command ends
    func testACommandEndsWithoutExitFunctions() throws {
        // Standard output is a file here, so the help text is still in the buffer when the command ends.
        let help = try run("telegram-all", ["--help"])
        XCTAssertEqual(help.status, 0)
        XCTAssertTrue(help.stdout.contains("OVERVIEW:"), help.stdout)
        XCTAssertTrue(help.stdout.contains("telegram-all help <subcommand>"), "the end of the text: \(help.stdout)")
        XCTAssertEqual(help.stderr, "")

        for (arguments, status, words) in [(["history"], Int32(64), "Missing expected argument '<chat-id>'"),
                                           (["me"], 64, "environment variables not set"),
                                           (["auth-status"], 1, "TELEGRAM_API_ID / TELEGRAM_API_HASH not set")] {
            let failed = try run("telegram-all", arguments)
            XCTAssertEqual(failed.reason, .exit, "\(arguments)")
            XCTAssertEqual(failed.status, status, "\(arguments)")
            XCTAssertTrue(failed.stderr.contains(words), "\(arguments): \(failed.stderr)")
            XCTAssertEqual(failed.stdout, "", "\(arguments)")
            XCTAssertFalse(failed.ranExitFunctions, "\(arguments)")
        }
    }

    // spectra-scenario: telegram-all-cli / CLI reads environment variables for authentication / a command without the variables
    func testACommandThatOpensTDLibNamesBothMissingVariables() throws {
        let refused = try run("telegram-all", ["me"])
        XCTAssertEqual(refused.status, 64)
        XCTAssertTrue(refused.stderr.contains("TELEGRAM_API_ID") && refused.stderr.contains("TELEGRAM_API_HASH"), refused.stderr)
    }
}
