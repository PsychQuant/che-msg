import Foundation
import CheMCPKit
import SlackWebLib

/// Answers `tools/list` and `tools/call` for che-slack-mcp. Holds no
/// credential: every call reads the Keychain again through `store`, and
/// `tools` reads nothing. The one thing it keeps from call to call is
/// `archiveMemory`, which copies of a handler share.
struct SlackToolHandler: Sendable {
    let store: SlackCredentialStore
    let client: SlackWebClient
    /// What stopped archive calls leave for the next ones.
    let archiveMemory = ArchiveMemory()
    /// The server's offset from UTC in seconds, asked at each archive call
    /// and used when it gives no `utc_offset` and the conversation has no
    /// day file yet; injectable so tests do not depend on the
    /// machine's time zone.
    var localOffsetSeconds: @Sendable () -> Int = { TimeZone.current.secondsFromGMT(for: Date()) }
    /// The current time, asked once at each archive call: the end of the
    /// thread lookback window and the run time the manifest records.
    /// Injectable so tests run on a fixed clock.
    var now: @Sendable () -> Date = { Date() }
    /// History pages one archive call reads at most; injectable so tests
    /// model the page limit with fewer messages.
    var archiveMaxPages = SlackToolHandler.archiveHistoryMaxPages
    /// The request budget of one archive call (`ArchiveRequestBudget`);
    /// injectable so tests use it up with fewer messages.
    var archiveRequestBudget = SlackToolHandler.archiveRequestBudget

    /// What ends a `save_files` call; injectable so tests reach it with few
    /// files.
    var fileSaveLimits = FileSaveLimits()

    /// Marks a saved file as one that came from someone else; injectable so
    /// tests make it fail.
    var markQuarantined: @Sendable (URL) throws -> Void = { try PartialFile.markQuarantined($0) }

    var resolver: WorkspaceResolver { WorkspaceResolver(store: store, archiveMemory: archiveMemory) }

    /// Every tool, in the order `tools/list` returns them.
    static let tools: [Tool] = [
        tool("list_workspaces",
             description: """
             List the imported Slack workspaces with their team id, domain and name, without calling Slack. \
             Pass a team id or domain as `workspace` to the other tools. Workspaces are imported in a terminal \
             with `slack-all auth import` or `slack-all auth import --from-desktop`.
             """,
             properties: [:]),
        tool("auth_status",
             description: """
             Check Slack sessions with auth.test: the workspace named by `workspace`, or every imported \
             workspace when it is omitted. Reports per workspace whether the session is valid and, if not, \
             error_class (sessionInvalid, rateLimited, enterpriseRestricted, slackError, network, \
             credentialUnavailable or teamMismatch) and a message saying what to do. One invalid session is \
             reported in the list, not as an error result.
             """,
             properties: workspaceProperty),
    ] + readTools + writeTools + archiveTools + fileTools

    /// The optional `workspace` argument every tool except
    /// `list_workspaces` takes (spec: slack-mcp-tools, "Workspace selection").
    static let workspaceProperty: [String: Value] = [
        WorkspaceResolver.argumentName: prop("string", """
            Team id (e.g. T0123ABCD) or domain (e.g. myteam for myteam.slack.com) of an imported workspace, \
            matched whole and ignoring case. May be omitted when exactly one workspace is imported.
            """),
    ]

    /// Runs one tool. Never throws: every failure is a result with
    /// `isError: true`, never a JSON-RPC protocol error.
    func callTool(name: String, arguments: [String: Value]?) async -> CallTool.Result {
        let arguments = arguments ?? [:]
        switch name {
        case "list_workspaces": return await listWorkspaces()
        case "auth_status": return await authStatus(arguments)
        case "list_conversations": return await listConversations(arguments)
        case "get_conversation_history": return await conversationHistory(arguments)
        case "get_thread_replies": return await threadReplies(arguments)
        case "get_user": return await user(arguments)
        case "search_messages": return await searchMessages(arguments)
        case "send_message": return await sendMessage(arguments)
        case "archive_conversation_to_markdown": return await archiveConversation(arguments)
        case "list_files": return await listFiles(arguments)
        case "save_files": return await saveFiles(arguments)
        default: return ToolResult.error("Unknown tool: \(name)")
        }
    }

    /// Selects the workspace from `arguments`, then runs `body` with it and
    /// its credential. Every tool that calls Slack runs inside this, so
    /// (spec: slack-mcp-tools, "Tool error results"):
    /// - a refused selection returns before `body`, so Slack is not called;
    /// - an error from `body` becomes the error result `ToolText.failure`
    ///   words.
    /// It never throws, so no failure becomes a JSON-RPC protocol error.
    func withWorkspace(_ arguments: [String: Value],
                       _ body: (ResolvedWorkspace) async throws -> CallTool.Result) async -> CallTool.Result {
        let selection: ResolvedWorkspace
        switch await resolver.resolve(arguments) {
        case .success(let resolved): selection = resolved
        case .failure(let failure): return failure.result
        }
        do {
            return try await body(selection)
        } catch {
            return ToolText.failure(error, in: selection.workspace).result
        }
    }

    // MARK: - list_workspaces

    private struct ListedWorkspace: Encodable {
        let team_id: String
        let domain: String
        let name: String
    }

    private struct WorkspaceList: Encodable {
        let workspaces: [ListedWorkspace]
        /// Set only when nothing is imported.
        let hint: String?
    }

    /// Reads only the index; the user id stays out, as the spec lists team
    /// id, domain and name.
    private func listWorkspaces() async -> CallTool.Result {
        let workspaces: [SlackWorkspace]
        do {
            workspaces = try await resolver.workspaces()
        } catch {
            return error.result
        }
        return ToolResult.json(WorkspaceList(
            workspaces: workspaces.map { ListedWorkspace(team_id: $0.teamID, domain: $0.domain, name: $0.name) },
            hint: workspaces.isEmpty ? ToolText.noWorkspaceImported : nil))
    }

    // MARK: - auth_status

    private struct StatusEntry: Encodable {
        let team_id: String
        let domain: String
        let name: String
        let valid: Bool
        let error_class: String?
        let message: String?
    }

    private struct StatusReport: Encodable {
        let workspaces: [StatusEntry]
    }

    /// Omitted `workspace` means every imported workspace, so two or more
    /// imported is not ambiguous here; the other selection rules apply as
    /// for every tool. Workspaces are checked one after another.
    private func authStatus(_ arguments: [String: Value]) async -> CallTool.Result {
        let targets: [SlackWorkspace]
        do throws(ToolFailure) {
            let argument = try WorkspaceResolver.argument(in: arguments)
            let imported = try await resolver.workspaces()
            if argument == .omitted {
                guard !imported.isEmpty else { throw ToolFailure(ToolText.noWorkspaceImported) }
                targets = imported
            } else {
                targets = [try WorkspaceResolver.select(argument, among: imported)]
            }
        } catch {
            return error.result
        }
        var entries: [StatusEntry] = []
        for workspace in targets {
            guard let entry = await check(workspace) else {
                return ToolResult.error("auth_status was cancelled.")
            }
            entries.append(entry)
        }
        return ToolResult.json(StatusReport(workspaces: entries))
    }

    /// One workspace's session, or nil when the call was cancelled. A
    /// credential that cannot be read is reported for its workspace as
    /// `credentialUnavailable` rather than failing the whole report.
    private func check(_ workspace: SlackWorkspace) async -> StatusEntry? {
        func invalid(_ errorClass: String, _ message: String) -> StatusEntry {
            StatusEntry(team_id: workspace.teamID, domain: workspace.domain, name: workspace.name,
                        valid: false, error_class: errorClass, message: message)
        }
        do {
            let credential = try await resolver.credential(for: workspace)
            let answer = try await client.authTest(credential: credential)
            guard answer.teamID == workspace.teamID else {
                return invalid("teamMismatch",
                               "auth.test with the credential stored for workspace \(ToolText.label(workspace)) "
                               + "answered for team \(answer.teamID). \(ToolText.importAgain(workspace))")
            }
            return StatusEntry(team_id: workspace.teamID, domain: workspace.domain, name: workspace.name,
                               valid: true, error_class: nil, message: nil)
        } catch let failure as ToolFailure {
            return invalid("credentialUnavailable", failure.message)
        } catch let error as SlackError {
            return invalid(ToolText.className(error), ToolText.describe(error, in: workspace))
        } catch {
            // `authTest` throws only `SlackError` and `CancellationError`.
            return nil
        }
    }

    // MARK: - Schema helpers

    static func prop(_ type: String, _ description: String) -> Value {
        .object(["type": .string(type), "description": .string(description)])
    }

    static func tool(_ name: String, description: String, properties: [String: Value],
                             required: [String] = []) -> Tool {
        Tool(name: name, description: description, inputSchema: .object([
            "type": .string("object"),
            "properties": .object(properties),
            "required": .array(required.map { .string($0) }),
        ]))
    }
}
