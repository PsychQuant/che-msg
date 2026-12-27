import Darwin
import XCTest
@testable import TelegramAllLib

/// Capability telegram-chat-cache (PsychQuant/che-msg#100), the store: where the cache lies, who can read
/// it, how it is written, and what happens when it cannot be used. Every test has its own directory in place
/// of the home directory; none touches the real one.
final class ChatCacheStoreTests: XCTestCase {
    private var home: URL!
    private var root: URL { home.appendingPathComponent(".che-msg") }
    private var telegram: URL { root.appendingPathComponent("telegram") }
    private var account: URL { telegram.appendingPathComponent("1234567") }
    private var aliases: URL { account.appendingPathComponent("aliases.json") }
    private var marks: URL { account.appendingPathComponent("last-read.json") }

    private static let morning = ISO8601DateFormatter().date(from: "2026-10-20T03:00:00Z")!

    override func setUpWithError() throws {
        home = FileManager.default.temporaryDirectory.appendingPathComponent("chat-cache-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        addTeardownBlock { [home, account] in
            for directory in [home!, account] { _ = chmod(directory.path, 0o700) }
            try? FileManager.default.removeItem(at: home!)
        }
    }

    private func cache(_ userId: Int64 = 1_234_567, now: Date = morning, lockTimeout: TimeInterval = 2,
                       owner: uid_t = getuid()) -> AccountCache {
        ChatCacheStore(root: root, now: { now }, lockTimeout: lockTimeout, owner: owner).account(userId)
    }

    private func mode(_ url: URL) -> mode_t? {
        var info = stat()
        return lstat(url.path, &info) == 0 ? info.st_mode & 0o7777 : nil
    }

    /// Every path below `directory`, relative to it, with its mode.
    private func tree(_ directory: URL) -> [String: mode_t] {
        let paths = (try? FileManager.default.subpathsOfDirectory(atPath: directory.path)) ?? []
        return Dictionary(uniqueKeysWithValues: paths.map { ($0, mode(directory.appendingPathComponent($0)) ?? 0) })
    }

    private func object(_ url: URL) throws -> NSDictionary {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? NSDictionary)
    }

    private func fileNumber(_ url: URL) throws -> ino_t {
        var info = stat()
        XCTAssertEqual(lstat(url.path, &info), 0)
        return info.st_ino
    }

    /// Writes `content` as the account's file `name`, in directories as the store makes them.
    private func plant(_ content: String, as name: String = "aliases.json") throws {
        try FileManager.default.createDirectory(at: account, withIntermediateDirectories: true)
        for directory in [root, telegram, account] { XCTAssertEqual(chmod(directory.path, 0o700), 0) }
        let file = account.appendingPathComponent(name)
        try Data(content.utf8).write(to: file)
        XCTAssertEqual(chmod(file.path, 0o600), 0)
    }

    private func startOver() { try? FileManager.default.removeItem(at: root) }

    private static let miraFile =
        #"{"aliases":{"mira":{"chat_id":777,"recorded_at":"2026-10-20T03:00:00Z","text":"Mira","title":"Mira Lune"}},"version":1}"#

    // MARK: - Where it lies

    // spectra-scenario: telegram-chat-cache / Working directory is a repository / the layout after one alias
    func testFirstUseCreatesTheLayoutOwnerOnlyAndNothingInTheWorkingDirectory() throws {
        let elsewhere = FileManager.default.temporaryDirectory.appendingPathComponent("cwd-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: elsewhere, withIntermediateDirectories: true)
        let before = FileManager.default.currentDirectoryPath
        XCTAssertTrue(FileManager.default.changeCurrentDirectoryPath(elsewhere.path))
        defer {
            _ = FileManager.default.changeCurrentDirectoryPath(before)
            try? FileManager.default.removeItem(at: elsewhere)
        }
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: "Mira Lune").unavailable)
        XCTAssertNil(cache().advanceLastReadMark(chatId: 777, to: 105, after: 0).unavailable)
        XCTAssertEqual(tree(home), [
            ".che-msg": 0o700, ".che-msg/telegram": 0o700, ".che-msg/telegram/1234567": 0o700,
            ".che-msg/.gitignore": 0o600, ".che-msg/telegram/1234567/.lock": 0o600,
            ".che-msg/telegram/1234567/aliases.json": 0o600, ".che-msg/telegram/1234567/last-read.json": 0o600,
        ])
        XCTAssertEqual(try String(contentsOf: root.appendingPathComponent(".gitignore"), encoding: .utf8), "*\n")
        XCTAssertEqual(tree(elsewhere), [:])
    }

    /// The root the server uses comes from the home directory. Only the path is compared; nothing is opened.
    func testDefaultRootIsInTheHomeDirectory() {
        XCTAssertEqual(ChatCacheStore.defaultRoot.path,
                       FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".che-msg").path)
    }

    func testReadingCreatesNothing() {
        XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil))
        XCTAssertEqual(cache().lastReadMark(chatId: 777), CacheRead(nil))
        XCTAssertEqual(tree(home), [:])
    }

    func testAnExistingGitignoreIsLeftAsItIs() throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let ignore = root.appendingPathComponent(".gitignore")
        try "telegram/\n".write(to: ignore, atomically: true, encoding: .utf8)
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable)
        XCTAssertEqual(try String(contentsOf: ignore, encoding: .utf8), "telegram/\n")
    }

    // spectra-scenario: telegram-chat-cache / Symbolic link in the cache path / what is refused and what is narrowed
    func testLinksAndForeignDirectoriesAreRefusedAndBroadPermissionsNarrowed() throws {
        for linked in ["", "telegram", "telegram/1234567", "telegram/1234567/aliases.json", "telegram/1234567/.lock"] {
            startOver()
            try plant(Self.miraFile)
            XCTAssertNil(cache().recordAliases(["Lune"], chatId: 888, title: nil).unavailable, linked)
            let place = linked.isEmpty ? root : root.appendingPathComponent(linked)
            let target = home.appendingPathComponent("target")
            try? FileManager.default.removeItem(at: target)
            try FileManager.default.moveItem(at: place, to: target)
            try FileManager.default.createSymbolicLink(at: place, withDestinationURL: target)
            let file = try Data(contentsOf: aliases), inTarget = tree(target)

            XCTAssertEqual(cache().recordAliases(["Nova"], chatId: 999, title: nil).unavailable, .unsafePath, linked)
            if linked.hasSuffix(".lock") {   // reading takes no lock, so it does not look at the file
                XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 777, linked)
            } else {
                XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .unsafePath), linked)
            }
            XCTAssertEqual(try Data(contentsOf: aliases), file, linked)
            XCTAssertEqual(tree(target), inTarget, linked)
        }

        startOver()
        try plant(Self.miraFile)
        XCTAssertEqual(cache(owner: getuid() + 1).alias(forKey: "mira"), CacheRead(nil, .unsafePath))
        XCTAssertEqual(cache(owner: getuid() + 1).recordAliases(["Lune"], chatId: 888, title: nil).unavailable, .unsafePath)
        XCTAssertEqual(try Data(contentsOf: aliases), Data(Self.miraFile.utf8))

        for directory in [root, telegram, account] { XCTAssertEqual(chmod(directory.path, 0o755), 0) }
        XCTAssertEqual(chmod(aliases.path, 0o644), 0)
        XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 777)
        XCTAssertEqual([root, telegram, account, aliases].map(mode), [0o700, 0o700, 0o700, 0o600])
    }

    /// Runs `/bin/chmod` with `arguments`, for the access entries `chmod(2)` cannot set.
    private func chmodTool(_ arguments: String...) throws {
        let process = try Process.run(URL(fileURLWithPath: "/bin/chmod"), arguments: arguments)
        process.waitUntilExit()
        XCTAssertEqual(process.terminationStatus, 0, "\(arguments)")
    }

    private func hasAccessList(_ url: URL) -> Bool {
        guard let list = acl_get_file(url.path, ACL_TYPE_EXTENDED) else { return false }
        acl_free(UnsafeMutableRawPointer(list))
        return true
    }

    private static let readableByEveryone = "everyone allow read,execute,readattr,file_inherit,directory_inherit"

    // spectra-scenario: telegram-chat-cache / Access entries that let others in / inherited and existing access entries
    func testAccessEntriesForOthersAreRemoved() throws {
        try chmodTool("+a", Self.readableByEveryone, home.path)
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable)
        XCTAssertNil(cache().advanceLastReadMark(chatId: 777, to: 105, after: 0).unavailable)
        let made = [root, telegram, account, aliases, marks, account.appendingPathComponent(".lock"),
                    root.appendingPathComponent(".gitignore")]
        XCTAssertEqual(made.filter(hasAccessList), [], "inherited when they were made")
        XCTAssertTrue(hasAccessList(home), "what is outside the cache is not touched")

        let used = [root, telegram, account, aliases]
        for place in used { try chmodTool("+a", Self.readableByEveryone, place.path) }
        XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 777)
        XCTAssertEqual(used.filter(hasAccessList), [], "there before the cache was read")

        try chmodTool("+a", Self.readableByEveryone, aliases.path)
        XCTAssertEqual(chflags(aliases.path, UInt32(UF_IMMUTABLE)), 0)
        defer { _ = chflags(aliases.path, 0) }
        XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .unsafePath), "an entry that cannot be removed")
    }

    // spectra-scenario: telegram-chat-cache / A cache file with a second name / a hard link in place of a cache file
    func testAFileWithASecondNameIsRefusedAndItsModeKept() throws {
        for name in ["aliases.json", ".lock"] {
            startOver()
            try plant(Self.miraFile)
            let file = account.appendingPathComponent(name), other = home.appendingPathComponent("other")
            try? FileManager.default.removeItem(at: file)
            try? FileManager.default.removeItem(at: other)
            try Data(Self.miraFile.utf8).write(to: other)
            XCTAssertEqual(chmod(other.path, 0o644), 0)
            XCTAssertEqual(link(other.path, file.path), 0)
            XCTAssertEqual(cache().recordAliases(["Lune"], chatId: 888, title: nil).unavailable, .unsafePath, name)
            if name == "aliases.json" { XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .unsafePath)) }
            XCTAssertEqual(mode(other), 0o644, name)
            XCTAssertEqual(try Data(contentsOf: other), Data(Self.miraFile.utf8), name)
        }
    }

    func testTwoAccountsDoNotShareACache() {
        XCTAssertNil(cache(1_234_567).recordAliases(["Mira"], chatId: 777, title: nil).unavailable)
        XCTAssertNil(cache(1_234_567).advanceLastReadMark(chatId: 777, to: 105, after: 0).unavailable)
        XCTAssertEqual(cache(7_654_321).alias(forKey: "mira"), CacheRead(nil))
        XCTAssertEqual(cache(7_654_321).lastReadMark(chatId: 777), CacheRead(nil))
    }

    // MARK: - Aliases and marks

    func testAliasesAndMarksAreStoredInTheDocumentedForm() throws {
        XCTAssertNil(cache().recordAliases(["Mira"], rememberAs: "mira-codes", chatId: 777, title: "Mira Lune").unavailable)
        XCTAssertEqual(cache().alias(forKey: "mira-codes"),
                       CacheRead(AliasRecord(chatId: 777, title: "Mira Lune", text: "mira-codes", recordedAt: "2026-10-20T03:00:00Z",
                                             remembered: true)))
        XCTAssertEqual(try object(aliases), ["version": 1, "aliases": [
            "mira": ["chat_id": 777, "recorded_at": "2026-10-20T03:00:00Z", "text": "Mira", "title": "Mira Lune"],
            "mira-codes": ["chat_id": 777, "recorded_at": "2026-10-20T03:00:00Z", "text": "mira-codes", "title": "Mira Lune",
                           "remembered": true],
        ]])
        XCTAssertNil(cache().advanceLastReadMark(chatId: -1_001, to: 105, after: 0).unavailable)
        XCTAssertEqual(try object(marks),
                       ["version": 1, "chats": ["-1001": ["message_id": 105, "updated_at": "2026-10-20T03:00:00Z"]]])
    }

    func testRecordingTheSameAliasAgainLeavesTheFileAlone() throws {
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: "Mira Lune").unavailable)
        let first = try Data(contentsOf: aliases), number = try fileNumber(aliases)
        let later = cache(now: Self.morning.addingTimeInterval(3600))
        XCTAssertNil(later.recordAliases(["MIRA"], chatId: 777, title: "Mira Lune").unavailable)
        XCTAssertEqual(try Data(contentsOf: aliases), first)
        XCTAssertEqual(try fileNumber(aliases), number, "the file must not be replaced when nothing changes")

        XCTAssertNil(later.recordAliases(["MIRA"], chatId: 777, title: "M. Lune").unavailable)
        XCTAssertEqual(later.alias(forKey: "mira"),
                       CacheRead(AliasRecord(chatId: 777, title: "M. Lune", text: "MIRA", recordedAt: "2026-10-20T04:00:00Z")))
    }

    /// What a search records in passing is a guess, and anyone can take a name: only the caller's own word
    /// moves an alias to another chat.
    // spectra-scenario: telegram-chat-cache / A stranger takes a recorded name / who may replace an alias
    func testOnlyRememberAsMovesAnAliasToAnotherChat() {
        for asked in [false, true] {
            startOver()
            XCTAssertNil(cache().recordAliases(asked ? [] : ["Mira"], rememberAs: asked ? "Mira" : nil, chatId: 777, title: "Mira Lune").unavailable)
            let first = cache().alias(forKey: "mira").value
            XCTAssertEqual(first?.remembered, asked)

            XCTAssertEqual(cache().recordAliases(["Mira"], chatId: 999, title: "Mira"), CacheRead(nil))
            XCTAssertEqual(cache().alias(forKey: "mira").value, first, "recorded in passing")

            XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: "M. Lune").unavailable)
            XCTAssertEqual(cache().alias(forKey: "mira").value?.title, "M. Lune", "the same chat, renamed")
            XCTAssertEqual(cache().alias(forKey: "mira").value?.remembered, asked, "still what it was")

            XCTAssertEqual(cache().recordAliases(["Mira"], rememberAs: "MIRA", chatId: 999, title: "Mira").value?.chatId, 777)
            XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 999)
            XCTAssertEqual(cache().alias(forKey: "mira").value?.remembered, true)
        }
    }

    func testAskingForAnAliasRecordedInPassingKeepsItAsAskedFor() {
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable)
        XCTAssertEqual(cache().recordAliases([], rememberAs: "Mira", chatId: 777, title: nil), CacheRead(nil))
        XCTAssertEqual(cache().alias(forKey: "mira").value?.remembered, true)
    }

    func testABlankTextIsNotRecorded() {
        XCTAssertNil(cache().recordAliases(["  ", "\u{3000}"], chatId: 777, title: nil).unavailable)
        XCTAssertEqual(tree(home), [:])
    }

    func testTheMarkNeverDecreases() {
        XCTAssertNil(cache().advanceLastReadMark(chatId: 777, to: 105, after: 0).unavailable)
        XCTAssertNil(cache().advanceLastReadMark(chatId: 777, to: 103, after: 0).unavailable)
        XCTAssertEqual(cache().lastReadMark(chatId: 777), CacheRead(105))
        XCTAssertEqual(cache().lastReadMark(chatId: 888), CacheRead(nil))
    }

    /// The mark is looked at again under the lock: another call can have moved it since this one read it.
    // spectra-scenario: telegram-chat-cache / Two calls answer at once / the mark another call left
    func testTheMarkMovesOnlyWhenTheAnswerCoversWhatFollowsTheStoredOne() {
        let table: [(stored: Int64?, to: Int64, after: Int64, before: Int64?, now: Int64)] = [
            (nil, 115, 112, nil, 115), (105, 115, 112, 105, 105), (112, 115, 112, 112, 115), (113, 115, 112, 113, 115),
            (120, 115, 112, 120, 120), (115, 115, 112, 115, 115),
        ]
        for row in table {
            startOver()
            if let stored = row.stored { XCTAssertNil(cache().advanceLastReadMark(chatId: 777, to: stored, after: 0).unavailable) }
            let move = cache().advanceLastReadMark(chatId: 777, to: row.to, after: row.after)
            XCTAssertEqual(move, CacheRead(MarkMove(before: row.before, now: row.now)), "\(row)")
            XCTAssertEqual(cache().lastReadMark(chatId: 777), CacheRead(row.now), "\(row)")
        }
    }

    // spectra-scenario: telegram-chat-cache / remember_as with no single result / alias keys
    func testAliasKeys() {
        let table = [("Mira Lune", "miralune"), (" MIRA  lune ", "miralune"), ("ＭｉｒａＬｕｎｅ", "miralune"),
                     ("mira-codes", "mira-codes"), ("Lune Mira", "lunemira"), ("   ", "")]
        for (text, key) in table { XCTAssertEqual(AliasKey.of(text), key, text) }
        XCTAssertEqual(AliasKey.of("王\u{3000}小\u{A0}明\n"), "王小明")
        XCTAssertEqual(AliasKey.of("a \u{301}b"), "a\u{301}b", "a space under a combining mark is a space too")
    }

    // MARK: - Writing

    // spectra-scenario: telegram-chat-cache / Two processes record different aliases at once / twenty changes at once
    func testChangesMadeAtOnceAreAllKept() {
        let writers = (1...20).map { _ in cache(lockTimeout: 60) }
        let slowest = LockedMaximum()
        // Several rounds, each from an empty directory: what several processes race for is the first use.
        for _ in 1...5 {
            startOver()
            DispatchQueue.concurrentPerform(iterations: 20) { index in
                let start = DispatchTime.now().uptimeNanoseconds
                XCTAssertNil(writers[index].recordAliases(["name \(index + 1)"], chatId: Int64(index + 1), title: nil).unavailable)
                XCTAssertNil(writers[index].advanceLastReadMark(chatId: 777, to: Int64(index + 1), after: 0).unavailable)
                slowest.note(DispatchTime.now().uptimeNanoseconds - start)
            }
            for index in 1...20 {
                XCTAssertEqual(cache().alias(forKey: "name\(index)").value?.chatId, Int64(index))
            }
            XCTAssertEqual(cache().lastReadMark(chatId: 777), CacheRead(20))
        }
        // The 2 s wait of the server is an estimate; this prints how long a change takes while 20 compete.
        print("chat cache: slowest of 20 competing pairs of changes: \(slowest.value / 1_000_000) ms")
    }

    // spectra-scenario: telegram-chat-cache / A write interrupted before the rename / leftover temporary file
    func testALeftoverTemporaryFileIsNotRead() throws {
        try plant(Self.miraFile)
        try plant(#"{"aliases":{"mira":{"chat_id":777,"recorded_at":"x","text":"Mira"},"lune":{"chat_id":888,"recorded_at":"x","text":"Lune"}},"version":1}"#,
                  as: ".aliases.json.0B8E.tmp")
        XCTAssertEqual(cache().alias(forKey: "lune"), CacheRead(nil))
        XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 777)
    }

    // spectra-scenario: telegram-chat-cache / Lock held by another process / the lock is not released in time
    func testALockHeldElsewhereIsWaitedForOnlySoLong() throws {
        try plant("x", as: "other.json")
        let lock = open(account.appendingPathComponent(".lock").path, O_RDWR | O_CREAT, 0o600)
        XCTAssertEqual(flock(lock, LOCK_EX | LOCK_NB), 0)
        let start = DispatchTime.now().uptimeNanoseconds
        XCTAssertEqual(cache(lockTimeout: 0.2).recordAliases(["Mira"], chatId: 777, title: nil).unavailable, .busy)
        XCTAssertGreaterThanOrEqual(DispatchTime.now().uptimeNanoseconds - start, 200_000_000)
        XCTAssertNil(mode(aliases))
        close(lock)
        XCTAssertNil(cache(lockTimeout: 0.2).recordAliases(["Mira"], chatId: 777, title: nil).unavailable)
        XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 777)
    }

    /// The lock can become free only after the time is up, which is too late as well. A wait that is over
    /// before it begins shows it without a race.
    // spectra-scenario: telegram-chat-cache / Lock obtained too late / the time is up before the lock is taken
    func testALockTakenAfterTheTimeIsUpIsNotUsed() throws {
        XCTAssertEqual(cache(lockTimeout: -1).recordAliases(["Mira"], chatId: 777, title: nil).unavailable, .busy)
        XCTAssertNil(mode(aliases))
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable, "the late lock was released")
    }

    // MARK: - When it cannot be used

    func testTheReasonsAreAClosedList() {
        XCTAssertEqual(CacheUnavailable.allCases.map(\.rawValue),
                       ["account_unknown", "unsafe_path", "unwritable", "corrupt", "unsupported_version", "busy"])
    }

    // spectra-scenario: telegram-chat-cache / Cache directory cannot be written / what each content of the alias file does
    func testWhatEachContentOfTheAliasFileDoes() throws {
        let corrupt = ["not JSON", "[]", #"{"aliases":{}}"#, #"{"aliases":{},"version":0}"#,
                       #"{"aliases":{"mira":{"recorded_at":"x","text":"Mira"}},"version":1}"#]
        for content in corrupt {
            startOver()
            try plant(content)
            XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .corrupt), content)
            XCTAssertEqual(try Data(contentsOf: aliases), Data(content.utf8), "reading changes nothing: \(content)")
            XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable, content)
            XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 777, content)
            let kept = account.appendingPathComponent("aliases.json.corrupt-20261020-030000")
            XCTAssertEqual(try Data(contentsOf: kept), Data(content.utf8), content)
        }
        for content in [#"{"aliases":{},"version":2}"#, #"{"names":["Mira"],"version":2}"#,
                        #"{"aliases":{},"version":9223372036854775807}"#, #"{"aliases":{},"version":9223372036854775808}"#] {
            startOver()
            try plant(content)
            XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .unsupportedVersion), content)
            XCTAssertEqual(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable, .unsupportedVersion, content)
            XCTAssertEqual(try Data(contentsOf: aliases), Data(content.utf8), content)
            XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: account.path).filter { $0.contains("aliases") },
                           ["aliases.json"], content)
        }
    }

    func testVersionsAreWholeNumbers() throws {
        for version in ["true", "1.5", #""1""#, "null"] {
            startOver()
            try plant(#"{"aliases":{},"version":\#(version)}"#)
            XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .corrupt), version)
        }
    }

    /// An earlier file set aside in the same second is not written over.
    func testAFileSetAsideIsNeverReplaced() throws {
        try plant("the first")
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable)
        try plant("the second")
        XCTAssertEqual(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable, .corrupt)
        XCTAssertEqual(try String(contentsOf: aliases, encoding: .utf8), "the second")
        XCTAssertEqual(try String(contentsOf: account.appendingPathComponent("aliases.json.corrupt-20261020-030000"),
                                  encoding: .utf8), "the first")
    }

    /// What is not a regular file in a cache file's place is set aside like other unreadable content, and
    /// reading it does not wait for a writer.
    func testAFifoInPlaceOfAFileIsCorrupt() throws {
        try plant("x", as: "other.json")
        XCTAssertEqual(mkfifo(aliases.path, 0o600), 0)
        XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .corrupt))
        XCTAssertNil(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable)
        XCTAssertEqual(cache().alias(forKey: "mira").value?.chatId, 777)
    }

    func testADirectoryThatCannotBeWrittenIsUnwritable() throws {
        try plant(Self.miraFile)
        XCTAssertEqual(chmod(account.path, 0o500), 0)
        XCTAssertEqual(cache().recordAliases(["Lune"], chatId: 888, title: nil).unavailable, .unwritable)
        XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .unwritable))
        XCTAssertEqual(cache().lastReadMark(chatId: 777), CacheRead(nil, .unwritable))
        XCTAssertEqual(mode(account), 0o500, "permissions are only ever narrowed")
        XCTAssertEqual(try Data(contentsOf: aliases), Data(Self.miraFile.utf8))
    }

    func testAMissingDirectoryThatCannotBeMadeIsUnwritable() {
        XCTAssertEqual(chmod(home.path, 0o500), 0)
        XCTAssertEqual(cache().lastReadMark(chatId: 777), CacheRead(nil, .unwritable))
        XCTAssertEqual(cache().advanceLastReadMark(chatId: 777, to: 105, after: 0).unavailable, .unwritable)
        XCTAssertEqual(tree(home), [:])
    }

    func testAFileInPlaceOfADirectoryIsUnwritable() throws {
        try Data("x".utf8).write(to: root)
        XCTAssertEqual(cache().recordAliases(["Mira"], chatId: 777, title: nil).unavailable, .unwritable)
        XCTAssertEqual(cache().alias(forKey: "mira"), CacheRead(nil, .unwritable))
        XCTAssertEqual(try Data(contentsOf: root), Data("x".utf8))
    }
}

/// The largest value noted, from any thread.
private final class LockedMaximum: @unchecked Sendable {
    private let lock = NSLock()
    private var largest: UInt64 = 0
    func note(_ value: UInt64) { lock.withLock { largest = max(largest, value) } }
    var value: UInt64 { lock.withLock { largest } }
}
