import Foundation

/// What ends a `save_files` call before every file was looked at (spec:
/// slack-files, "Saving again"). Our own choices, without a measurement
/// behind them.
struct FileSaveLimits: Sendable {
    /// Downloads and session checks: the archive's number.
    var requests = SlackToolHandler.archiveRequestBudget
    /// Counted from when the list is read. A download still running then is
    /// ended.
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
    /// Every wanted file was looked at and none failed or was left. Says
    /// nothing about those in `cannot_be_saved`.
    let complete: Bool
    let counts: Counts
    let files: [Entry]
    let files_not_shown: Int?
    let left: Int
    /// Links and unavailable files.
    let cannot_be_saved: Int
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
    /// Those of `left` that are canvases with a copy on disk.
    var savedCanvasesLeft = 0
    var stopped: FileSaveReport.StopReason?
    var retryAfterSeconds: Int?
    /// Nil when no list was read.
    var listingComplete: Bool?
    var directMessageFilesLeftOut: Int?
    /// Nil when nothing is left out for its place.
    var undetermined: UndeterminedFiles?
    var undeterminedNote: String?
    /// The file whose download the end of the time cut off.
    var cutOff: String?
    var warning: String?

    private var cannotBeSaved: Int { count(.link) + count(.unavailable) }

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
                              cannot_be_saved: cannotBeSaved,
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
            notes.append("This call \(why), so \(left == 1 ? "1 file was" : "\(left) files were") not looked at. Calling "
                         + "again with the same arguments goes on with what is not saved yet.")
            if count(.failed) > 0 {
                notes.append("Files that failed are tried again on every call and use its budget; to leave them out, name "
                             + "the others in file_ids.")
            }
        }
        if let cutOff {
            notes.append("The time ended while \(cutOff) was downloaded; nothing of it was kept, and the next call begins it "
                         + "anew. When that happens again, name the others in file_ids to leave it out.")
        }
        if savedCanvasesLeft > 0 {
            notes.append("\(savedCanvasesLeft == 1 ? "1 of them is a canvas" : "\(savedCanvasesLeft) of them are canvases") "
                         + "already saved, only not compared with Slack again. Each call compares the ones not compared for "
                         + "longest first; with more canvases than one call can fetch, complete stays false.")
        }
        if cannotBeSaved > 0 {
            notes.append("This tool cannot save \(cannotBeSaved) of the files: those with the status link or unavailable.")
        }
        if listingComplete == false {
            notes.append("The list of files is longer than one call reads, so older files were not looked at, and calling "
                         + "again does not reach them; use conversation_id, or list_files and file_ids.")
        }
        if let undeterminedNote { notes.append(undeterminedNote) }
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
