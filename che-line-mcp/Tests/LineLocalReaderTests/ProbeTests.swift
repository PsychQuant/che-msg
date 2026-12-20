import Darwin
import Foundation
import os
import Testing
@testable import LineLocalReader

func withScratch<T>(_ body: (URL) throws -> T) throws -> T {
    let fm = FileManager.default
    // Foundation shortens /private/var to the /var alias even after resolving links.
    // Use a canonical root so O_NOFOLLOW_ANY rejects only the links under test.
    let root = URL(fileURLWithPath: "/private/tmp", isDirectory: true)
        .appendingPathComponent("line-tests-\(UUID().uuidString)", isDirectory: true)
    try fm.createDirectory(at: root, withIntermediateDirectories: false,
                           attributes: [.posixPermissions: 0o700])
    defer { try? fm.removeItem(at: root) }
    return try body(root)
}

struct ProbeTests {
    let primary = "0123456789abcdef0123456789abcdef.edb"

    @Test func requirePositiveEvidenceThatLineIsClosed() {
        #expect(LineAppState.classify(exitCode: 0, hasDiagnostics: false) == .running)
        #expect(LineAppState.classify(exitCode: 1, hasDiagnostics: false) == .closed)
        #expect(LineAppState.classify(exitCode: 1, hasDiagnostics: true) == .unknown)
        #expect(LineAppState.classify(exitCode: 3, hasDiagnostics: false) == .unknown)
    }

    @Test func rejectRunningOrUnknownAndDiscardChangedState() throws {
        try withScratch { root in
            try Data(repeating: 0, count: 16).write(to: root.appendingPathComponent(primary))
            for state in [LineAppState.running, .unknown] {
                let result = NativeProbe(directory: root, appState: { state }).inspect()
                #expect(result.reason == (state == .running ? "line_running" : "line_state_unknown"))
                #expect(result.primaryCount == 0 && result.unknownHeaders == 0)
                let encoded = try #require(try JSONSerialization.jsonObject(with: lineJSON(result)) as? [String: Any])
                #expect(encoded["line_state"] as? String == state.rawValue)
            }
            let check = OSAllocatedUnfairLock(initialState: false)
            let result = NativeProbe(directory: root, appState: {
                check.withLock { alreadyChecked in
                    defer { alreadyChecked = true }
                    return alreadyChecked ? .running : .closed
                }
            }).inspect()
            #expect(result.reason == "line_state_changed")
            #expect(result.primaryCount == 0 && result.unknownHeaders == 0)
        }
    }

    // spectra-scenario: line-path0-reader / Diagnose native storage
    // spectra-scenario: line-path0-reader / Diagnose native storage / One unknown header
    @Test func unknownHeadersDoNotProveEncryptionOrRevealPrivateData() throws {
        try withScratch { root in
            let db = root.appendingPathComponent(primary)
            let payload = Data(repeating: 0, count: 16) + Data("NO-PRIVATE-TEXT".utf8)
            try payload.write(to: db)
            let before = try FileManager.default.contentsOfDirectory(atPath: root.path)
            let result = NativeProbe(directory: root).inspect()
            #expect(result.primaryCount == 1)
            #expect(result.unknownHeaders == 1)
            #expect(result.reason == "unrecognized_header")
            #expect(result.syncState == "unknown")
            #expect(!result.canReadMessages)
            let json = String(decoding: try JSONEncoder().encode(result), as: UTF8.self)
            for value in ["NO-PRIVATE-TEXT", "0123456789abcdef", root.path, ".edb"] {
                #expect(!json.contains(value))
            }
            #expect(try Data(contentsOf: db) == payload)
            #expect(try FileManager.default.contentsOfDirectory(atPath: root.path) == before)
        }
    }

    // spectra-scenario: line-path0-reader / Do not promote file signatures to message access
    // spectra-scenario: line-path0-reader / Do not promote file signatures to message access / SQLite with unknown schema
    @Test func signatureAloneIsNotAMessageSource() throws {
        try withScratch { root in
            try Data("SQLite format 3\0".utf8).write(to: root.appendingPathComponent(primary))
            let result = NativeProbe(directory: root).inspect()
            #expect(result.primaryCount == 1)
            #expect(result.sqliteHeaders == 1)
            #expect(result.reason == "unsupported_version")
            #expect(!result.canReadMessages)
        }
    }

    @Test func extensionlessCacheCannotMaskUnknownPrimary() throws {
        try withScratch { root in
            try Data(repeating: 0, count: 16).write(to: root.appendingPathComponent(primary))
            let second = String(repeating: "a", count: 32)
            try Data("SQLite format 3\0".utf8).write(to: root.appendingPathComponent(second))
            let result = NativeProbe(directory: root).inspect()
            #expect(result.primaryCount == 1 && result.auxiliaryCount == 1)
            #expect(result.sqliteHeaders == 1 && result.unknownHeaders == 1)
            #expect(result.reason == "unrecognized_header" && !result.canReadMessages)
        }
    }

    @Test func countOnlyKnownNamesAndLocations() throws {
        try withScratch { root in
            let probe = NativeProbe(directory: root)
            #expect(probe.inspect().reason == "store_missing")
            let missing = NativeProbe(directory: root.appendingPathComponent("absent"))
            #expect(missing.inspect().reason == "store_missing")
            try FileManager.default.createDirectory(at: root.appendingPathComponent("AutoSuggest"),
                                                    withIntermediateDirectories: false)
            for path in ["AutoSuggest/" + primary, "album_" + primary, "keep_" + primary,
                         "random.edb", primary + "-wal", primary + "-shm", "[LINE]sample.txt"] {
                try Data(repeating: 1, count: 16).write(to: root.appendingPathComponent(path))
            }
            let aux = probe.inspect()
            #expect(aux.primaryCount == 0)
            #expect(aux.auxiliaryCount == 3)
            #expect(aux.reason == "store_missing")
            try Data([0, 1]).write(to: root.appendingPathComponent(primary))
            #expect(probe.inspect().shortHeaders == 1)
            #expect(probe.inspect().reason == "short_header")
        }
    }

    @Test func unsafeSourcesAndMissingPermission() throws {
        try withScratch { root in
            let fm = FileManager.default
            let dir = root.appendingPathComponent("db")
            try fm.createDirectory(at: dir, withIntermediateDirectories: false)
            let db = dir.appendingPathComponent(primary)
            let other = root.appendingPathComponent("outside")
            try Data("SQLite format 3\0".utf8).write(to: other)
            let probe = NativeProbe(directory: dir)
            try fm.createSymbolicLink(at: db, withDestinationURL: other)
            #expect(probe.inspect().reason == "unsafe_source")
            #expect(probe.inspect().sqliteHeaders == 0)
            try fm.removeItem(at: db)
            try fm.linkItem(at: other, to: db)
            #expect(probe.inspect().unsafeFiles == 1)
            try fm.removeItem(at: db)
            #expect(mkfifo(db.path, 0o600) == 0)
            #expect(probe.inspect().unsafeFiles == 1)
            let alias = root.appendingPathComponent("link")
            try fm.createSymbolicLink(at: alias, withDestinationURL: dir)
            #expect(NativeProbe(directory: alias).inspect().reason == "unsafe_source")
            let parentAlias = root.appendingPathComponent("parent")
            try fm.createSymbolicLink(at: parentAlias, withDestinationURL: root)
            #expect(NativeProbe(directory: parentAlias.appendingPathComponent("db")).inspect().reason == "unsafe_source")
            try fm.removeItem(at: db)
            try Data([0]).write(to: db)
            if geteuid() != 0 {
                #expect(chmod(db.path, 0) == 0)
                #expect(probe.inspect().reason == "permission_denied")
            }
        }
    }
}
