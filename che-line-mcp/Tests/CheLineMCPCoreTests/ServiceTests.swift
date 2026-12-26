import Foundation
import Testing
import os
import CheMCPKit
import LineLocalReader
@testable import CheLineMCPCore

private func records() -> [AccountSnapshot] {
    let me = Person("me", "範例")
    let message = Message("m1", at: Date(timeIntervalSince1970: 100), order: 0,
                          text: "集合", sender: me, isOutgoing: true)
    return [AccountSnapshot("a1", revision: "1", timeZone: TimeZone(secondsFromGMT: 0),
                            chats: [Chat("c7", title: "讀書會", messages: [message], members: [me])],
                            me: me, profiles: [me], contacts: [me])]
}

struct ServiceTests {
    @Test func onlyReadSnapshotsWhileClosed() async throws {
        for state in [LineAppState.running, .unknown] {
            let service = LineService(operations: [.history], snapshot: {
                Issue.record("read a snapshot without first confirming LINE was closed")
                return records()
            }, appState: { state })
            let result = try await service.call("get_chat_history", arguments: ["chat_id": "c7"])
            #expect(result.isError == true)
            let reason = state == .running ? "line_running" : "line_state_unknown"
            #expect(result.structuredContent?.objectValue?["reason"]?.stringValue == reason)
        }
        let opened = OSAllocatedUnfairLock(initialState: false)
        let service = LineService(operations: [.history], snapshot: {
            opened.withLock { $0 = true }
            return records()
        }, appState: { opened.withLock { $0 ? .running : .closed } })
        let interrupted = try await service.call("get_chat_history", arguments: ["chat_id": "c7"])
        #expect(interrupted.isError == true)
        #expect(interrupted.structuredContent?.objectValue?["reason"] == "line_state_changed")
        #expect(!String(describing: interrupted).contains("集合"))
    }
    @Test func statusSeparatesFileEvidenceFromRegisteredMessageTools() async throws {
        let probe: @Sendable () -> LocalStatus = { LocalStatus() }
        // Registering a route must not turn a missing file into a readable one.
        // A diagnostic must not materialize a snapshot to inspect its routes.
        let reader: @Sendable () throws -> [AccountSnapshot] = {
            Issue.record("unexpected snapshot")
            return []
        }
        let cases: [(LineService, String)] = [
            (LineService(probe: probe), "not_configured"),
            (LineService(probe: probe, operations: [.history]), "not_configured"),
            (LineService(probe: probe, operations: [.chats], snapshot: reader), "metadata_only"),
            (LineService(probe: probe, operations: [.history], snapshot: reader), "configured"),
            (LineService(probe: probe, operations: [.search], snapshot: reader), "configured")
        ]
        for (service, readerStatus) in cases {
            let result = try await service.call("get_local_status", arguments: [:])
            let status = try #require(result.structuredContent?.objectValue)
            #expect(status["reader_status"]?.stringValue == readerStatus)
            #expect(status["can_read_messages"]?.boolValue == false)
            #expect(status["reason"] == "store_missing")
            #expect(status["sync_state"] == "unknown")
        }
        for op in [ReadOperation.history, .search] {
            let service = LineService(probe: { LocalStatus(reason: "ready") },
                                      operations: [op], snapshot: reader)
            let result = try await service.call("get_local_status", arguments: [:])
            #expect(result.structuredContent?.objectValue?["can_read_messages"] == true)
        }
        let noReader = LineService(probe: { LocalStatus(reason: "ready") })
        let status = try await noReader.call("get_local_status", arguments: [:])
        #expect(status.structuredContent?.objectValue?["can_read_messages"] == false)
    }

    // spectra-scenario: line-path0-reader / Start and list tools without a verified reader
    // spectra-scenario: line-path0-reader / Start and list tools without a verified reader / Cold start
    @Test func noProbeUntilExplicitCall() async throws {
        let service = LineService(probe: { Issue.record("unexpected probe"); return LocalStatus() })
        for _ in 0..<2 {
            let tools = await service.tools
            #expect(tools.map(\.name) == ["get_local_status"])
            let tool = try #require(tools.first)
            #expect(tool.annotations.readOnlyHint == true && tool.annotations.openWorldHint == false)
            #expect(tool.inputSchema.objectValue?["additionalProperties"] == false)
        }
    }

    // spectra-scenario: line-path0-reader / Reject unsupported requests
    // spectra-scenario: line-path0-reader / Reject unsupported requests / Unrecognized input
    @Test func unknownAndInvalidRoutesCannotProbe() async throws {
        let service = LineService(probe: { Issue.record("unexpected probe"); return LocalStatus() })
        for name in ["get_chats", "send_message", "mark_as_read", "logout", "unsupported"] {
            await #expect(throws: MCPError.self) {
                try await service.call(name, arguments: [:])
            }
        }
        for (name, raw) in [("transport", "web"), ("path", "/private/DO-NOT-LEAK")] {
            let result = try await service.call("get_local_status", arguments: [name: .string(raw)])
            #expect(result.isError == true)
            #expect(result.structuredContent?.objectValue?["reason"] == "invalid_arguments")
            #expect(!String(describing: result).contains(raw))
        }
    }

    @Test func readCapabilitiesAndJSON() async throws {
        let service = LineService(operations: Set(ReadOperation.allCases), snapshot: records, appState: { .closed })
        let tools = await service.tools
        #expect(tools.count == 10)
        #expect(Set(tools.map(\.name)).count == tools.count)
        #expect(tools.allSatisfy { $0.annotations.readOnlyHint == true })
        for op in ReadOperation.allCases {
            var args: [String: Value] = ["account_id": "a1"]
            switch op {
            case .history, .chat, .members, .search: args["chat_id"] = "c7"
            case .user: args["user_id"] = "me"
            default: break
            }
            if op == .search { args["query"] = "集合" }
            if op == .chatSearch { args["query"] = "讀書" }
            let result = try await service.call(op.rawValue, arguments: args)
            #expect(result.isError == false)
            #expect(result.structuredContent?.objectValue?["items"]?.arrayValue?.count == 1)
            guard case let .text(json, _, _) = result.content.first else {
                Issue.record("Expected JSON text"); continue
            }
            #expect(try JSONDecoder().decode(Value.self, from: Data(json.utf8)) == result.structuredContent)
        }
    }

    @Test func rejectParametersBeforeReading() async throws {
        let service = LineService(operations: [.history], snapshot: { Issue.record("unexpected snapshot"); return [] })
        let denied: [[String: Value]] = [
            [:], ["chat_id": .null], ["chat_id": 42], ["chat_id": " "],
            ["chat_id": "c7", "limit": true], ["chat_id": "c7", "limit": 0],
            ["chat_id": "c7", "limit": "10"], ["chat_id": "c7", "limit": 10_001],
            ["chat_id": "c7", "sql": "hidden"], ["chat_id": "c7", "from_message_id": "m1", "cursor": "opaque"],
        ]
        for args in denied {
            let error = try await service.call("get_chat_history", arguments: args)
            #expect(error.structuredContent?.objectValue?["reason"] == "invalid_arguments")
        }
    }

    @Test func noSnapshotOrMissingOutputPermission() async throws {
        let unverified = LineService(operations: Set(ReadOperation.allCases), outputs: Set(OutputOperation.allCases))
        #expect(await unverified.tools.map(\.name) == ["get_local_status"])
        let noRoot = LineService(operations: [.chats], snapshot: records, outputs: Set(OutputOperation.allCases))
        #expect(await noRoot.tools.map(\.name) == ["get_local_status", "get_chats"])
        let unavailable = LineService(operations: [.chats], snapshot: { throw ReadFailure("/private/DO-NOT-ECHO") },
                                      appState: { .closed })
        let failure = try await unavailable.call("get_chats", arguments: [:])
        #expect(failure.isError == true && failure.structuredContent?.objectValue?["reason"] == "unknown")
        #expect(!String(describing: failure).contains("DO-NOT-ECHO"))
    }

    @Test func authorizedOutputsAreNotReadOnly() async throws {
        let dir = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        let fm = FileManager.default
        try fm.createDirectory(at: dir, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(at: dir) }
        let out = LocalOutput(root: dir, sourceRoot: URL(fileURLWithPath: "/test-data/line"))
        let service = LineService(snapshot: records, output: out, outputs: Set(OutputOperation.allCases),
                                  appState: { .closed })
        let tools = await service.tools
        #expect(tools.count == 4)
        #expect(tools.dropFirst().allSatisfy { $0.annotations.readOnlyHint == false })
        let chat: Value = "c7"
        let path = dir.appendingPathComponent("summary.md").path
        let result = try await service.call("dump_chat_to_markdown",
                                            arguments: ["chat_id": chat, "output_path": .string(path)])
        #expect(result.isError == false && fm.fileExists(atPath: path))
        #expect(!String(describing: result).contains("集合"))
        let args: [String: Value] = ["chat_id": chat, "output_dir": .string(dir.path)]
        let archive = try await service.call("archive_chat_to_markdown", arguments: args)
        #expect(archive.structuredContent?.objectValue?["bookmark_safe"] == false)
        #expect(archive.structuredContent?.objectValue?["new_messages"] == 1)
        let media = try await service.call("download_message_media",
                                           arguments: args.merging(["message_id": "m1"]) { lhs, _ in lhs })
        #expect(media.isError == true && media.structuredContent?.objectValue?["reason"] == "media_not_cached")
    }
}
