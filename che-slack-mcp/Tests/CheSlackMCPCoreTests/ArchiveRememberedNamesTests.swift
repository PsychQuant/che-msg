import Foundation
import CheMCPKit
import Testing
@testable import CheSlackMCPCore
import SlackWebLib

/// spec: slack-chat-archive, "Work remembered between calls": the names a
/// cancelled or failed call found for a message it did not keep are used for
/// that message by the next calls to the same server process, and for
/// nothing else. Runs are at 2026-11-01 11:05 (`1793502300`).
@Suite("archive_conversation_to_markdown remembers the names of a message a stopped call did not keep")
struct ArchiveRememberedNamesTests {
    typealias Conversation = ThreadedConversation

    static let dayFile = "T01/C01/2026-11-01.md"

    static func mentions(_ users: Range<Int>) -> String { users.map { "<@U\($0)>" }.joined(separator: " ") }

    /// 5 posts from U02, the second newest mentioning U100 to U119.
    static let twentyMentions: Conversation = {
        var posts = Conversation.posts(5, newest: 1_793_502_240)
        posts[1].text = mentions(100..<120)
        return Conversation(posts: posts)
    }()

    // spectra-scenario: slack-chat-archive / Calls always cancelled while one message's names are looked up / a message that mentions 20 users and calls cancelled at request 12
    @Test("spec: a message with 20 mentions and calls cancelled at the 12th request: each call goes on with the names the ones before did not find")
    func twentyMentionsCancelledAtTwelve() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let server = try await RunningServer()

        let outcomes = await server.untilComplete(stoppedAt: 12, into: output, Self.twentyMentions.answer)

        #expect(outcomes.map(\.lookedUp) == [
            ["U02"] + (100..<110).map { "U\($0)" },   // the last one cancelled
            (109..<120).map { "U\($0)" },             // the last one cancelled
            ["U119", "U02"],                          // U02 again, for the message after
            [],
        ])
        #expect(outcomes.map { $0.result.isError == true } == [true, true, false, false])
        #expect(outcomes.last?.complete == true)
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == 5 && Set(archived) == Self.twentyMentions.allTS)
        #expect(try output.read(Self.dayFile)
            .contains((100..<120).map { "@Name U\($0)" }.joined(separator: " ")))
    }

    // spectra-scenario: slack-chat-archive / Calls always cancelled while one message's names are looked up / a reply that mentions 20 users and calls cancelled at request 12
    @Test("spec: the same inside a thread, for a reply with 20 mentions")
    func insideAThread() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100", replies: [
            .init(ts: "1793498701.000100", user: "U03", text: Self.mentions(100..<120)),
            .init(ts: "1793498702.000100", user: "U03"),
        ])])
        let server = try await RunningServer()

        let outcomes = await server.untilComplete(stoppedAt: 12, into: output, conversation.answer)

        #expect(outcomes.last?.complete == true)
        let archived = try BudgetedArchive.archived(output)
        #expect(archived.count == 3 && Set(archived) == conversation.allTS)
        #expect(try !output.read(Self.dayFile).contains("@U1"))
    }

    /// The second message is stopped while the first one, whose names came
    /// from two calls, waits to be written with it.
    // spectra-scenario: slack-chat-archive / Calls stopped at one message after another / two messages and calls cancelled at request 4
    @Test("spec: a message finished by one call is written with the names of the call before, also when this one is stopped at the message after it")
    func twoMessagesInARow() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [
            .init(ts: "1793502240.000100", user: "U02", text: Self.mentions(100..<102)),
            .init(ts: "1793502180.000100", user: "U03", text: Self.mentions(200..<201)),
        ])
        let server = try await RunningServer()

        let outcomes = await server.untilComplete(stoppedAt: 4, into: output, conversation.answer)

        #expect(outcomes.map(\.lookedUp) == [["U02", "U100", "U101"], ["U101", "U03", "U200"], ["U200"], []])
        #expect(try output.read(Self.dayFile).components(separatedBy: "\n")
            .filter { $0.hasPrefix("**") || $0.hasPrefix("@") }
            == ["**11:03 Name U03**：", "@Name U200", "**11:04 Name U02**：", "@Name U100 @Name U101"])
    }

    // spectra-scenario: slack-chat-archive / A later day file cannot be written / the message before it is written, the one after it is not
    @Test("spec: the names are dropped once their message is in its day file, also when the call then fails at the next day's file")
    func laterDayFileFails() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let stopped = Conversation.Post(ts: "1793412300.000100", user: "U04", text: Self.mentions(100..<103))
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100"), stopped])
        let nextDay = output.url.appendingPathComponent(Self.dayFile)
        let server = try await RunningServer()

        _ = await server.archive(stoppedAt: 4, into: output, Conversation(posts: [stopped]).answer)
        let failed = await server.archive(into: output) { call in
            try? FileManager.default.createDirectory(at: nextDay, withIntermediateDirectories: true)
            return conversation.answer(call)
        }
        #expect(failed.result.isError == true && failed.lookedUp == ["U02", "U101", "U102"])
        #expect(try output.read("T01/C01/2026-10-31.md").contains("@Name U100 @Name U101 @Name U102"))
        try FileManager.default.removeItem(at: nextDay)
        let third = await server.archive(into: output, conversation.answer)

        #expect(third.complete && third.lookedUp == ["U02", "U04", "U100", "U101", "U102"])
    }

    /// The first reply's sender is known from the stopped call, so the
    /// budget keeps nothing free for a lookup of that user.
    @Test("a mention of a user whose name is remembered for another reply counts as a mention, not as a sender still to look up")
    func rememberedSenderMentionedLater() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let conversation = Conversation(posts: [.init(ts: "1793498700.000100", replies: [
            .init(ts: "1793498701.000100", user: "U03", text: "<@U05>"),
            .init(ts: "1793498702.000100", user: "U04", text: Self.mentions(1000..<2100) + " <@U03>"),
        ])])
        var server = try await RunningServer()
        _ = await server.archive(stoppedAt: 5, into: output, conversation.answer)
        server.handler.archiveRequestBudget = 1

        let second = await server.archive(into: output, conversation.answer)

        #expect(second.lookedUp.contains("U04") && !second.lookedUp.contains("U03"))
        let file = try output.read(Self.dayFile)
        #expect(file.contains(" Name U03**") && file.contains(" @U03"))
    }

    /// A rate limit the client gives up on ends the call with a result that
    /// is not an error; its names are remembered all the same.
    @Test("a call stopped by a rate limit or a network error is gone on with the same way",
          arguments: [ScriptedAnswer.response(status: 429, headers: ["Retry-After": "301"], body: "{}"),
                      .fail(URLError(.timedOut))])
    func otherStops(failure: ScriptedAnswer) async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let server = try await RunningServer()

        _ = await server.archive(stoppedAt: 12, by: failure, into: output, Self.twentyMentions.answer)
        let second = await server.archive(into: output, Self.twentyMentions.answer)

        #expect(second.lookedUp == (109..<120).map { "U\($0)" } + ["U02"])
    }

    /// The message whose lookups a call was cancelled in, from U04, who is
    /// renamed before the next call; an older message, and one posted later.
    static func renamed(olderFrom older: String) async throws -> (lookedUp: [[String]], headers: [String]) {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let posts: [Conversation.Post] = [.init(ts: "1793502180.000100", user: "U04", text: mentions(100..<120)),
                                          .init(ts: "1793502120.000100", user: older)]
        let before = Conversation(posts: posts)
        let after = Conversation(posts: [.init(ts: "1793502240.000100", user: "U04")] + posts)
        let newName: @Sendable (Conversation) -> MethodTransport.Responder = { conversation in
            { call in
                call.parameters["user"] == "U04" ? .body(ArchiveFake.user("U04", display: "New Name"))
                    : conversation.answer(call)
            }
        }
        let server = try await RunningServer()
        _ = await server.archive(stoppedAt: 12, into: output, before.answer)
        let second = await server.archive(into: output, newName(before))
        let third = await server.archive(into: output, newName(after))
        #expect(second.complete && third.complete)
        return ([second.lookedUp, third.lookedUp],
                try output.read(dayFile).components(separatedBy: "\n").filter { $0.hasPrefix("**") })
    }

    // spectra-scenario: slack-chat-archive / A user renamed after a stopped call / the sender of a message whose lookups were cancelled
    @Test("spec: a user renamed after a cancelled call has the name found then in that one message, and the new name in the next")
    func renamedUser() async throws {
        let (lookedUp, headers) = try await Self.renamed(olderFrom: "U02")

        #expect(lookedUp == [(109..<120).map { "U\($0)" } + ["U02"], ["U04"]])
        #expect(headers == ["**11:02 Name U02**：", "**11:03 Name U04**：", "**11:04 New Name**："])
    }

    /// The name this call found is the newer one, so it is used for both.
    @Test("a name the call looks up itself, for another message, is used before the remembered one")
    func ownLookupFirst() async throws {
        let (lookedUp, headers) = try await Self.renamed(olderFrom: "U04")

        #expect(lookedUp == [(109..<120).map { "U\($0)" } + ["U04"], ["U04"]])
        #expect(headers == ["**11:02 New Name**：", "**11:03 New Name**：", "**11:04 New Name**："])
    }

    // spectra-scenario: slack-chat-archive / A call that ends normally forgets / a range above the message is read in between
    @Test("spec: a call that ends without an error or a rate limit drops the names, also when it did not get to the message")
    func normalEndForgets() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let server = try await RunningServer()
        let posts = Self.twentyMentions.posts

        _ = await server.archive(stoppedAt: 12, into: output, Self.twentyMentions.answer)
        let range = await server.archive(["after_ts": .string(posts[1].ts)], into: output, Self.twentyMentions.answer)
        let third = await server.archive(into: output, Self.twentyMentions.answer)

        #expect(range.complete && range.lookedUp == ["U02"])
        #expect(third.lookedUp == ["U02"] + (100..<120).map { "U\($0)" })
    }

    // spectra-scenario: slack-chat-archive / What one call remembers is for one archive / another conversation and another output directory
    @Test("spec: names are not used for another conversation or another output_dir")
    func oneArchiveOnly() async throws {
        let output = TemporaryDirectory(), elsewhere = TemporaryDirectory()
        defer { output.remove(); elsewhere.remove() }
        let server = try await RunningServer()
        let everyone = ["U02"] + (100..<120).map { "U\($0)" }

        _ = await server.archive(stoppedAt: 12, into: output, Self.twentyMentions.answer)
        let otherConversation = await server.archive(["conversation_id": .string("C02")], into: output,
                                                     Self.twentyMentions.answer)
        let otherDirectory = await server.archive(into: elsewhere, Self.twentyMentions.answer)
        let same = await server.archive(into: output, Self.twentyMentions.answer)

        #expect(otherConversation.lookedUp == everyone)
        #expect(otherDirectory.lookedUp == everyone)
        #expect(same.lookedUp == (109..<120).map { "U\($0)" } + ["U02"])
    }

    // spectra-scenario: slack-chat-archive / The workspace is removed / removed and imported again between two calls
    @Test("spec: once a tool call finds that the workspace is no longer imported, nothing found for it is used")
    func removedWorkspace() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let server = try await RunningServer()

        _ = await server.archive(stoppedAt: 12, into: output, Self.twentyMentions.answer)
        try await server.handler.store.saveWorkspaces([Fake.beta])
        _ = await server.handler.callTool(name: "list_workspaces", arguments: nil)
        try await server.handler.store.saveWorkspaces([Fake.alpha])
        let second = await server.archive(into: output, Self.twentyMentions.answer)

        #expect(second.lookedUp == ["U02"] + (100..<120).map { "U\($0)" })
    }

    // spectra-scenario: slack-chat-archive / The workspace is removed while an archive runs / removed and imported again during a call that is cancelled
    @Test("spec: a call that started before its workspace was found removed leaves nothing for the calls after")
    func removedDuringACall() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        let server = try await RunningServer()
        let handler = server.handler

        let first = await server.archive(stoppedAt: 12, meanwhile: {
            try? await handler.store.saveWorkspaces([Fake.beta])
            _ = await handler.callTool(name: "list_workspaces", arguments: nil)
            try? await handler.store.saveWorkspaces([Fake.alpha])
        }, into: output, Self.twentyMentions.answer)
        let second = await server.archive(into: output, Self.twentyMentions.answer)

        #expect(first.result.isError == true && first.lookedUp.count == 11)
        #expect(second.lookedUp == ["U02"] + (100..<120).map { "U\($0)" })
    }

    /// Nothing of it reaches the disk: a name may appear only in a day file.
    @Test("a stopped call leaves no name in the manifest and no other file, and a restarted server starts over")
    func restart() async throws {
        let output = TemporaryDirectory()
        defer { output.remove() }
        var conversation = Self.twentyMentions
        conversation.posts[1].text = Self.mentions(100..<130)

        for _ in 1...3 {
            let server = try await RunningServer()
            let outcome = await server.archive(stoppedAt: 20, into: output, conversation.answer)
            #expect(outcome.result.isError == true && outcome.calls.count == 20)
            #expect(try BudgetedArchive.archived(output) == [conversation.posts[0].ts])
            #expect(output.listing() == ["T01", "T01/C01", Self.dayFile, ArchiveManifestTests.manifestPath])
            #expect(try !output.read(ArchiveManifestTests.manifestPath).contains("Name U"))
        }
    }
}
