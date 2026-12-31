import Foundation

/// What ends a `save_files` call before every file was looked at (spec:
/// slack-files, "Saving again"). Our own choices, without a measurement
/// behind them.
struct FileSaveLimits: Sendable {
    /// Downloads and session checks: the archive's number.
    var requests = SlackToolHandler.archiveRequestBudget
    /// Counted from the end of the listing; a file begun is finished, so
    /// that one on a slow connection is saved at all.
    var seconds = 300
    /// Bytes downloaded, 1 GiB. Not applied to a call's first file.
    var bytes = 1 << 30
    /// `files.list` pages: 10000 files.
    var listPages = 100
    /// Files named in the answer.
    var shown = 300
}

/// The answer of `save_files`.
struct FileSaveReport: Encodable {
    enum Status: String, Encodable {
        case failed, saved, link, unavailable, skipped
    }

    struct Entry: Encodable {
        let id: String
        var name: String?
        var kind: String?
        let status: Status
        var path: String?
        var bytes: Int?
        var url: String?
        var reason: String?
        var note: String?
    }

    struct Counts: Encodable {
        let saved: Int
        let skipped: Int
        let failed: Int
        let links: Int
        let unavailable: Int
    }

    enum StopReason: String, Encodable {
        case request_budget, time_budget, byte_budget, rate_limited
    }

    let _notice = SlackToolHandler.messageNotice
    let team_id: String
    let output_dir: String
    let complete: Bool
    let counts: Counts
    let files: [Entry]
    let files_not_shown: Int?
    let left: Int
    let listing_complete: Bool?
    let direct_message_files_left_out: Int?
    let undetermined_files_left_out: Int?
    let undetermined_file_ids: [String]?
    let stopped_reason: StopReason?
    let retry_after_seconds: Int?
    let note: String?
    let warning: String?
}

/// What a `save_files` call has done so far.
struct FileSaveProgress {
    var entries: [FileSaveReport.Entry] = []
    var left = 0
    var stopped: FileSaveReport.StopReason?
    var retryAfterSeconds: Int?
    /// Nil when no list was read.
    var listingComplete: Bool?
    var directMessageFilesLeftOut: Int?
    /// Nil when nothing is left out for its place.
    var undetermined: UndeterminedFiles?
    var warning: String?

    func count(_ status: FileSaveReport.Status) -> Int { entries.count { $0.status == status } }

    /// Failures first and skipped files last, because the end is what is not
    /// shown past `limit`.
    func report(teamID: String, outputDir: String, limit: Int) -> FileSaveReport {
        let order: [FileSaveReport.Status] = [.failed, .saved, .link, .unavailable, .skipped]
        let sorted = order.flatMap { status in entries.filter { $0.status == status } }
        let counts = FileSaveReport.Counts(saved: count(.saved), skipped: count(.skipped), failed: count(.failed),
                                           links: count(.link), unavailable: count(.unavailable))
        return FileSaveReport(team_id: teamID, output_dir: outputDir,
                              complete: left == 0 && counts.failed == 0 && listingComplete != false
                                  && (undetermined?.count ?? 0) == 0, counts: counts,
                              files: Array(sorted.prefix(limit)),
                              files_not_shown: sorted.count > limit ? sorted.count - limit : nil, left: left,
                              listing_complete: listingComplete,
                              direct_message_files_left_out: directMessageFilesLeftOut,
                              undetermined_files_left_out: undetermined?.count,
                              undetermined_file_ids: undetermined?.shownIDs, stopped_reason: stopped,
                              retry_after_seconds: retryAfterSeconds, note: note, warning: warning)
    }

    private var note: String? {
        var notes: [String] = []
        if let stopped {
            let why = switch stopped {
            case .request_budget: "used its budget of Slack requests"
            case .time_budget: "used its time"
            case .byte_budget: "downloaded as much as one call may"
            case .rate_limited: "was rate limited by Slack"
            }
            notes.append("This call \(why), so \(left) files were not looked at. Calling again with the same arguments goes "
                         + "on with them.")
        }
        if listingComplete == false {
            notes.append("The list of files is longer than one call reads, so older files were not looked at, and calling "
                         + "again does not reach them; use conversation_id, or list_files and file_ids.")
        }
        if let unclear = undetermined?.note { notes.append(unclear) }
        return notes.isEmpty ? nil : notes.joined(separator: " ")
    }
}

/// An error that ended a call after it had saved files.
struct FileSaveInterrupted: Error {
    let cause: any Error
    let saved: Int

    var kept: String {
        "This call had saved \(saved) \(saved == 1 ? "file" : "files") before that; calling again goes on from there."
    }
}
