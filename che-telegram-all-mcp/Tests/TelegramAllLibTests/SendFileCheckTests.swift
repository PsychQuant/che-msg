import XCTest
@testable import TelegramAllLib

/// Paths are checked before anything is sent (PsychQuant/che-msg#116): only
/// absolute paths to existing regular files outside the closed list of
/// protected directories pass, symlinks resolved, letter case ignored.
final class SendFileCheckTests: XCTestCase {
    private var home: String!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("send-file-check-\(UUID().uuidString)").path
        try FileManager.default.createDirectory(atPath: home, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(atPath: home)
    }

    private func makeFile(_ relative: String, bytes: Int = 4) throws -> String {
        let path = home + "/" + relative
        try FileManager.default.createDirectory(
            atPath: (path as NSString).deletingLastPathComponent, withIntermediateDirectories: true)
        XCTAssertTrue(FileManager.default.createFile(atPath: path, contents: Data(repeating: 0x41, count: bytes)))
        return path
    }

    private func rejection(_ paths: [String], environment: [String: String] = [:]) -> SendFileCheckError? {
        do {
            _ = try SendFileCheck.check(paths, home: home, environment: environment)
            return nil
        } catch let error as SendFileCheckError {
            return error
        } catch {
            XCTFail("unexpected error \(error)")
            return nil
        }
    }

    // spec-example: telegram-file-sending / A path under the ssh directory is refused
    func testAPathUnderTheSSHDirectoryIsRefused() throws {
        let notes = try makeFile("notes.txt")
        let key = try makeFile(".ssh/id_ed25519")
        XCTAssertEqual(rejection([notes, key]), SendFileCheckError(path: key, reason: .inProtectedDirectory))
    }

    // spec-example: telegram-file-sending / A symlink into the server data directory is refused
    func testASymlinkIntoTheServerDataDirectoryIsRefused() throws {
        let binlog = try makeFile("Library/Application Support/che-telegram-all-mcp/tdlib/td.binlog")
        let link = home + "/Desktop/db"
        try FileManager.default.createDirectory(atPath: home + "/Desktop", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: binlog)
        XCTAssertEqual(rejection([link]), SendFileCheckError(path: link, reason: .inProtectedDirectory))
    }

    // spec-example: telegram-file-sending / Letter case does not get past the list
    func testLetterCaseDoesNotGetPastTheList() throws {
        let key = try makeFile(".SSH/key")
        XCTAssertEqual(rejection([key]), SendFileCheckError(path: key, reason: .inProtectedDirectory))
    }

    // spec-example: telegram-file-sending / Non-file entries are refused
    func testNonFileEntriesAreRefused() throws {
        let missing = home + "/missing.txt"
        let cases: [(String, SendFileRejection)] = [
            ("relative/file.txt", .notAbsolute),
            (missing, .notFound),
            (home, .notARegularFile),
        ]
        for (entry, reason) in cases {
            XCTAssertEqual(rejection([entry]), SendFileCheckError(path: entry, reason: reason), entry)
        }
    }

    func testReasonsReadAsTheSpecWritesThem() {
        XCTAssertEqual(SendFileRejection.notAbsolute.rawValue, "not absolute")
        XCTAssertEqual(SendFileRejection.notFound.rawValue, "not found")
        XCTAssertEqual(SendFileRejection.notARegularFile.rawValue, "not a regular file")
        XCTAssertEqual(SendFileRejection.inProtectedDirectory.rawValue, "in a protected directory")
        XCTAssertEqual(SendFileRejection.notAnImage.rawValue, "not an image")
        XCTAssertEqual(SendFileRejection.protectedFile.rawValue, "protected file")
    }

    func testEveryListedDirectoryIsProtected() throws {
        for relative in [".gnupg/k", ".aws/credentials", ".kube/config", ".docker/config.json",
                         "Library/Keychains/login.keychain-db", ".config/gh/hosts.yml"] {
            let file = try makeFile(relative)
            XCTAssertEqual(rejection([file]), SendFileCheckError(path: file, reason: .inProtectedDirectory), relative)
        }
    }

    func testGHConfigDirIsProtectedOnlyWhenSetAndNotEmpty() throws {
        let token = try makeFile("custom-gh/hosts.yml")
        XCTAssertNil(rejection([token]))
        XCTAssertNil(rejection([token], environment: ["GH_CONFIG_DIR": ""]))
        XCTAssertEqual(rejection([token], environment: ["GH_CONFIG_DIR": home + "/custom-gh"]),
                       SendFileCheckError(path: token, reason: .inProtectedDirectory))
    }

    /// `/System/Volumes/Data` + a path on the data volume names the same
    /// directory through an APFS firmlink, under a different string that
    /// `realpath` keeps; the check compares directory identity, not text.
    func testTheDataVolumeAliasOfAProtectedDirectoryIsRefused() throws {
        let key = try makeFile(".ssh/id_ed25519")
        let resolved = try XCTUnwrap(realpath(key, nil).map { pointer -> String in
            defer { free(pointer) }
            return String(cString: pointer)
        })
        let alias = "/System/Volumes/Data" + resolved
        guard FileManager.default.fileExists(atPath: alias) else {
            throw XCTSkip("no data-volume alias for \(resolved) on this system")
        }
        XCTAssertEqual(rejection([alias]), SendFileCheckError(path: alias, reason: .inProtectedDirectory))
    }

    // spec-example: telegram-file-sending / Browser data directories are refused
    func testBrowserDataDirectoriesAreRefused() throws {
        for relative in ["Library/Cookies/Cookies.binarycookies", "Library/Safari/History.db",
                         "Library/Application Support/Google/Chrome/Default/Cookies",
                         "Library/Application Support/Firefox/Profiles/a.default/cookies.sqlite"] {
            let file = try makeFile(relative)
            XCTAssertEqual(rejection([file]), SendFileCheckError(path: file, reason: .inProtectedDirectory), relative)
        }
    }

    // spectra-scenario: telegram-file-sending / A file inside a protected directory refuses the whole call / Safari's container and the other listed browsers are refused
    func testSafarisContainerAndTheOtherListedBrowsersAreRefused() throws {
        for relative in ["Library/Containers/com.apple.Safari/Data/Library/Cookies/Cookies.binarycookies",
                         "Library/Application Support/BraveSoftware/Brave-Browser/Default/Cookies",
                         "Library/Application Support/Microsoft Edge/Default/Cookies",
                         "Library/Application Support/Arc/User Data/Default/Cookies",
                         "Library/Application Support/Chromium/Default/Cookies",
                         "Library/Application Support/Vivaldi/Default/Cookies",
                         "Library/Application Support/com.operasoftware.Opera/Default/Cookies"] {
            let file = try makeFile(relative)
            XCTAssertEqual(rejection([file]), SendFileCheckError(path: file, reason: .inProtectedDirectory), relative)
        }
        for relative in ["Library/Containers/com.example.notes/Data/notes.txt",
                         "Library/Application Support/Arcade/notes.txt"] {
            XCTAssertNil(rejection([try makeFile(relative)]), relative)
        }
    }

    // spec-example: telegram-file-sending / Any tool's settings under the config directory are refused
    func testAnyToolsSettingsUnderTheConfigDirectoryAreRefused() throws {
        for relative in [".config/gh/hosts.yml", ".config/other-tool/settings.json"] {
            let file = try makeFile(relative)
            XCTAssertEqual(rejection([file]), SendFileCheckError(path: file, reason: .inProtectedDirectory), relative)
        }
    }

    func testAGitHubConfigDirectoryLinkedOutOfTheConfigDirectoryIsRefused() throws {
        let hosts = try makeFile("dotfiles/gh/hosts.yml")
        try FileManager.default.createDirectory(atPath: home + "/.config", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: home + "/.config/gh", withDestinationPath: home + "/dotfiles/gh")
        for path in [home + "/.config/gh/hosts.yml", hosts] {
            XCTAssertEqual(rejection([path]), SendFileCheckError(path: path, reason: .inProtectedDirectory), path)
        }
    }

    // spec-example: telegram-file-sending / A credential file in the home directory is refused
    func testACredentialFileInTheHomeDirectoryIsRefused() throws {
        for name in [".netrc", ".git-credentials", ".npmrc", ".pypirc"] {
            let file = try makeFile(name)
            XCTAssertEqual(rejection([file]), SendFileCheckError(path: file, reason: .protectedFile), name)
        }
        let link = home + "/Desktop/netrc-copy"
        try FileManager.default.createDirectory(atPath: home + "/Desktop", withIntermediateDirectories: true)
        try FileManager.default.createSymbolicLink(atPath: link, withDestinationPath: home + "/.netrc")
        XCTAssertEqual(rejection([link]), SendFileCheckError(path: link, reason: .protectedFile))
        XCTAssertNil(rejection([try makeFile("projects/.npmrc")]))
    }

    // spec-example: telegram-file-sending / An env file anywhere is refused
    func testAnEnvFileAnywhereIsRefused() throws {
        for relative in ["project/.env", "project/.env.local", "project/.ENV", "project/.env.\u{301}x"] {
            let file = try makeFile(relative)
            XCTAssertEqual(rejection([file]), SendFileCheckError(path: file, reason: .protectedFile), relative)
        }
        let toEnv = home + "/link.txt"
        try FileManager.default.createSymbolicLink(atPath: toEnv, withDestinationPath: home + "/project/.env")
        XCTAssertEqual(rejection([toEnv]), SendFileCheckError(path: toEnv, reason: .protectedFile))
        let notes = try makeFile("project/notes.txt")
        let namedEnv = home + "/.env"
        try FileManager.default.createSymbolicLink(atPath: namedEnv, withDestinationPath: notes)
        XCTAssertEqual(rejection([namedEnv]), SendFileCheckError(path: namedEnv, reason: .protectedFile))
        XCTAssertNil(rejection([try makeFile("project/.environment"), try makeFile("project/env.txt")]))
    }

    func testANameThatOnlyStartsLikeAProtectedDirectoryPasses() throws {
        let file = try makeFile(".sshx/notes.txt")
        XCTAssertNil(rejection([file]))
    }

    func testAcceptedFilesKeepInputOrderAndSize() throws {
        let a = try makeFile("a.txt", bytes: 3)
        let b = try makeFile("b.txt", bytes: 5)
        let checked = try SendFileCheck.check([b, a], home: home, environment: [:])
        XCTAssertEqual(checked.map(\.path), [b, a])
        XCTAssertEqual(checked.map(\.byteCount), [5, 3])
    }
}
