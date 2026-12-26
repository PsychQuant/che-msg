import Darwin
import Foundation
import Testing
@testable import LineLocalReader

struct LoadedLibraryTests {
    let start = Date(timeIntervalSince1970: 1_800_000_000)
    let initial = [
        BackgroundRow("測試第一筆資料", minute: 480),
        BackgroundRow("測試第二筆資料", minute: 481),
        BackgroundRow("測試第三筆資料", minute: 482)
    ]
    let extra = BackgroundRow("重複的內容也要保留", minute: 483)
    let raw = Data("2026.12.14 星期一\n08:00 測試第一筆資料\n08:01 測試第二筆資料\n08:02 測試第三筆資料\n".utf8)

    // spectra-scenario: line-ax-export / Save the first loaded portion
    @Test func firstSnapshotIsPrivateAndShowsObservedTimes() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            #expect(throws: ReadFailure("export_missing")) { try library.snapshot() }
            let saved = try library.update(at: start, read: { LoadedTranscript(initial, skipped: 1, title: "B") })
            #expect(saved.status == "created" && saved.added == 3 && saved.skipped == 1)
            let account = try library.snapshot()
            let chat = try #require(account.chats.first)
            #expect(chat.title == "B" && chat.messages.count == 3)
            let observedOnly = chat.messages.allSatisfy { $0.observationOnly }
            #expect(observedOnly)
            let page = try QuerySession().read(Query(.history, chatID: chat.chatID), from: [account])
            let reply = try #require(try JSONSerialization.jsonObject(with: lineJSON(page)) as? [String:Any])
            #expect(reply["partial"] as? Bool == true)
            #expect(reply["source"] as? String == "line-background")
            let items = try #require(reply["items"] as? [[String:Any]])
            #expect(items.first?["sent_at"] is NSNull && items.first?["observed_at"] != nil)
            var info = stat()
            #expect(lstat(root.appendingPathComponent(LoadedLibrary.journalName).path, &info) == 0)
            #expect(info.st_mode & 0o777 == 0o600)
            let repeated = try library.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            #expect(repeated.status == "current" && repeated.added == 0)
        }
    }

    // spectra-scenario: line-ax-export / Append a unique overlap
    @Test func onlyAppendTheVerifiedSuffixLeavingOriginalAlone() throws {
        try withScratch { root in
            let file = root.appendingPathComponent("random.txt")
            try raw.write(to: file)
            let library = LoadedLibrary(root: root)
            let before = try library.snapshot()
            let sample = LoadedTranscript(initial + [extra, extra], title: "B")
            let saved = try library.update(at: start, read: { sample })
            #expect(saved.status == "updated" && saved.added == 2 && saved.matched == 3)
            let after = try library.snapshot()
            #expect(before.revision != after.revision)
            #expect(before.chats.first?.chatID == after.chats.first?.chatID)
            #expect(after.chats.first?.messages.count == 5)
            #expect(after.chats.first?.messages.filter(\.observationOnly).count == 2)
            #expect(try Data(contentsOf: file) == raw)
            let repeated = try library.update(at: start, read: { sample })
            #expect(repeated.added == 0)
            try Data("2026.12.14 星期一\n08:00 其他\n".utf8).write(to: file)
            #expect(throws: ReadFailure("source_changed")) { try library.snapshot() }
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A fragment stored as AD
    @Test func fragmentStoredAsTheAdvertisementLabelTakesTheRealName() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "AD") })
            let saved = try library.update(at: start, read: { LoadedTranscript(initial + [extra], title: "讀書會") })
            #expect(saved.status == "updated" && saved.added == 1 && saved.matched == 3)
            let chats = try library.snapshot().chats
            #expect(chats.map(\.title) == ["讀書會"])
            #expect(chats.first?.messages.count == 4)
            // A capture without a name keeps the one stored.
            let unnamed = try library.update(at: start, read: { LoadedTranscript(initial + [extra, extra]) })
            #expect(unnamed.status == "updated" && unnamed.added == 1)
            #expect(try library.snapshot().chats.map(\.title) == ["讀書會"])
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A verified capture without news
    @Test func verifiedCaptureWithoutNewMessagesNamesTheFragment() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "AD") })
            let saved = try library.update(at: start, read: { LoadedTranscript(initial, title: "讀書會") })
            #expect(saved.status == "current" && saved.added == 0 && saved.matched == 3)
            let chat = try #require(try library.snapshot().chats.first)
            #expect(chat.title == "讀書會" && chat.messages.count == 3)
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A named chat comes first
    @Test func namedChatIsPreferredOverAFragmentStoredAsAD() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let rows = (0..<20).map { BackgroundRow("合成訊息第\($0)筆", minute: 480 + $0) }
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[0..<5]), title: "AD") })
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[8..<13]), title: "讀書會") })
            let saved = try library.update(at: start, read: { LoadedTranscript(rows, title: "讀書會") })
            #expect(saved.status == "updated" && saved.added == 7)
            #expect(try library.snapshot().chats.map(\.title).sorted { ($0 ?? "") < ($1 ?? "") } == ["AD", "讀書會"])
        }
    }

    // spectra-scenario: line-ax-export / Continue a fragment stored under the advertisement label / A capture without a name
    @Test func captureWithoutANameDoesNotChooseTheNamedChat() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let rows = (0..<20).map { BackgroundRow("合成訊息第\($0)筆", minute: 480 + $0) }
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[0..<5]), title: "AD") })
            _ = try library.update(at: start, read: { LoadedTranscript(Array(rows[8..<13]), title: "讀書會") })
            #expect(throws: ReadFailure("ambiguous_overlap")) {
                try library.update(at: start, read: { LoadedTranscript(rows, title: nil) })
            }
            #expect(try library.snapshot().chats.map(\.messages.count).sorted() == [5, 5])
        }
    }

    // spectra-scenario: line-ax-export / Reject a gap or ambiguity
    @Test func neverGuessTheAccountOrCommitOnViewChange() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let input = LoadedTranscript(initial + [extra])
            try raw.write(to: root.appendingPathComponent("a.txt"))
            #expect(throws: ReadFailure("view_changed")) {
                try library.update(at: start, read: { input }, validate: { throw ReadFailure("view_changed") })
            }
            #expect(throws: ReadFailure("insufficient_overlap")) {
                try library.update(at: start, read: { LoadedTranscript([extra]) })
            }
            try raw.write(to: root.appendingPathComponent("b.txt"))
            #expect(throws: ReadFailure("ambiguous_overlap")) { try library.update(at: start, read: { input }) }
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(LoadedLibrary.journalName).path))
        }
    }

    @Test func olderLoadedRowsDoNotDisguiseTheVerifiedTail() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            let visible = [BackgroundRow("前一天已經存在的訊息", minute: 470)] + initial + [extra]
            let updated = try library.update(at: start, read: { LoadedTranscript(visible, title: "B") })
            #expect(updated.added == 1 && updated.matched == 3)
            let saved = try library.snapshot()
            #expect(saved.chats.first?.messages.count == 4)
        }
    }

    @Test func repeatedAnchorInLongerVisibleWindowMustNotBeGuessed() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            _ = try library.update(at: start, read: { LoadedTranscript(initial, title: "B") })
            let visible = [extra] + initial + [extra] + initial + [extra]
            #expect(throws: ReadFailure("ambiguous_overlap")) {
                try library.update(at: start, read: { LoadedTranscript(visible, title: "B") })
            }
            #expect(try library.snapshot().chats.first?.messages.count == 3)
        }
    }

    @Test func keepCommasInOutgoingMessagesAndRejectChangedFiles() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            let visible = LoadedTranscript([
                BackgroundRow("Hello, everyone", minute: 480),
                BackgroundRow("Hello, again", minute: 481),
                BackgroundRow("See you, tomorrow", minute: 482)
            ], title: "A")
            _ = try library.update(at: start, read: { visible })
            let repeatCall = try library.update(at: start, read: { visible })
            #expect(repeatCall.status == "current")
            let file = root.appendingPathComponent(LoadedLibrary.journalName)
            let original = try Data(contentsOf: file)
            #expect(throws: ReadFailure("source_changed")) {
                try library.update(at: start, read: {
                    try self.raw.write(to: root.appendingPathComponent("added.txt"))
                    return LoadedTranscript(visible.rows + [self.extra], title: "A")
                })
            }
            #expect(try Data(contentsOf: file) == original)
        }
    }

    @Test func separateChatsCannotContaminateOneAnotherAndGapsAreExplicit() throws {
        try withScratch { root in
            let library = LoadedLibrary(root: root)
            for name in ["A", "B"] {
                let result = try library.update(at: start, read: { LoadedTranscript(initial, title: name) })
                #expect(result.status == "created")
            }
            let other = [extra, extra, extra]
            #expect(throws: ReadFailure("history_gap")) {
                try library.update(at: start, read: { LoadedTranscript(other, title: "B") })
            }
            #expect(try library.snapshot().chats.count == 2)
        }
    }
}
