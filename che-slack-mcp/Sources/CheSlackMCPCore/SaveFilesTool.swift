import Foundation
import CheMCPKit
import SlackWebLib

/// `save_files` (spec: slack-files, "Saving files").
extension SlackToolHandler {
    /// `file_ids`: one `files.info` request each.
    static let saveFileIDsLimit = 100
    /// `max_file_bytes`: 100 MiB by default, enough for documents, images
    /// and short recordings; up to the 1 GiB one call downloads.
    static let maxFileBytes = IntegerBounds(range: 1...(1 << 30), defaultValue: 100 << 20)

    static func saveFilesRequest(_ args: ToolArguments) throws(ToolFailure) -> FileSaver.Request {
        let outputDir = try args.absoluteDirectory("output_dir")
        if case let .string(given)? = args.values["output_dir"] { try ArchiveDirectory.checkGiven(given) }
        let ids = try args.optionalIDs("file_ids", limit: saveFileIDsLimit)
        let filter = try FileFilter(args)
        guard try args.flag("all") != (ids != nil) else {
            throw ToolFailure("Give either file_ids, the ids of the files to save, or all: true.")
        }
        guard ids == nil || filter == .wholeWorkspace else {
            throw ToolFailure("conversation_id and include_direct_messages go with all: true, not with file_ids.")
        }
        return FileSaver.Request(selection: ids.map(FileSaver.Selection.chosen) ?? .all(filter), outputDir: outputDir,
                                 maxFileBytes: try args.integer("max_file_bytes", maxFileBytes))
    }

    func saveFiles(_ arguments: [String: Value]) async -> CallTool.Result {
        await checked(arguments, Self.saveFilesRequest) { request, selection in
            let teamID = selection.workspace.teamID
            try ArchiveDirectory(withoutConversationIn: request.outputDir, teamID: teamID).checkPlace()
            let saver = FileSaver(client: client, credential: selection.credential, teamID: teamID, request: request,
                                  limits: fileSaveLimits, now: now, markQuarantined: markQuarantined)
            do {
                try await saver.run()
            } catch {
                let saved = saver.progress.count(.saved)
                throw saved == 0 ? error : FileSaveInterrupted(cause: error, saved: saved)
            }
            return ToolResult.json(saver.progress.report(teamID: teamID, outputDir: request.outputDir.path,
                                                         limit: fileSaveLimits.shown))
        }
    }
}
