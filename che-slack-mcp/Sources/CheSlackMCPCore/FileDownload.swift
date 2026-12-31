import Foundation
import SlackWebLib

/// The download of one file into a `PartialFile`, and the checks before it
/// is put in place (spec: slack-files, "Downloads that are not the file").
final class FileDownload {
    /// An answer that is not saved.
    struct Refused: Error {
        let reason: String
        /// Whether a session that ended would explain it.
        var checksSession = false
    }

    let partial: PartialFile
    private let item: FileSaver.Item
    private let maxBytes: Int
    private let markQuarantined: @Sendable (URL) throws -> Void
    private var contentType = ""
    /// The first bytes of a canvas, for the checks of its tags.
    private var head = Data()
    private static let headBytes = 256 * 1024

    init(item: FileSaver.Item, maxBytes: Int,
         markQuarantined: @escaping @Sendable (URL) throws -> Void) throws(ToolFailure) {
        self.item = item
        self.markQuarantined = markQuarantined
        self.maxBytes = maxBytes
        partial = try item.directory.partialFile()
    }

    private var isCanvas: Bool { item.file.kind == .canvas }
    private var isPage: Bool { ["text/html", "application/xhtml+xml"].contains(contentType) }
    private var isJSON: Bool { contentType.hasSuffix("/json") || contentType.hasSuffix("+json") }

    func run(_ client: SlackWebClient, _ credential: SlackCredential) async throws {
        do {
            _ = try await client.downloadFile(from: item.address, maxBytes: maxBytes, credential: credential, began: { type in
                contentType = SlackListedFile.mediaType(type)
                if let reason = isCanvas ? canvasTypeRefusal : uploadTypeRefusal {
                    throw Refused(reason: reason, checksSession: true)
                }
            }, receive: { piece in
                try partial.write(piece)
                if isCanvas, head.count < Self.headBytes { head.append(piece) }
            })
        } catch let error as SlackDownloadError {
            throw Self.refused(error)
        }
        if !isCanvas, let size = item.file.size, size != partial.size {
            throw Refused(reason: "Slack sent \(partial.size) bytes, but lists the file with \(size).", checksSession: true)
        }
        if isCanvas, isPage, Self.isSignInPage(head) {
            throw Refused(reason: "Slack answered with what looks like a sign-in page instead of the canvas.", checksSession: true)
        }
        guard isCanvas, let saved = item.saved, saved.size > 0, let copy else { return }
        guard let copyHead = copy.head else {
            throw Refused(reason: "The copy saved before could not be read, so it was kept; move it aside to save the canvas.")
        }
        if hasFormOrScript, !copy.isUnchanged, !Self.hasFormOrScript(copyHead) {
            throw Refused(reason: "Slack answered with a page that has a form or a script, which the copy saved before does "
                          + "not have, so the copy was kept; move it aside to save the page.", checksSession: true)
        }
    }

    /// Why an answer of this content type is not the canvas.
    private var canvasTypeRefusal: String? {
        guard isPage || contentType == "text/plain" else {
            return "Slack answered with neither a page nor text instead of the canvas."
        }
        guard let saved = item.saved, saved.size > 0, (saved.name as NSString).pathExtension.lowercased() != canvasExtension else { return nil }
        return "Slack answered with another type than that of the copy saved before, so the copy was kept; move it aside to "
            + "save the answer."
    }

    /// Why an answer of this content type is not the uploaded file. Slack
    /// reports errors as pages and as JSON; for a file that is one itself
    /// only its size tells them apart.
    private var uploadTypeRefusal: String? {
        let file = item.file
        if isPage, !file.isHTML { return "Slack answered with a web page instead of the file." }
        if isJSON, !file.isJSON { return "Slack answered with JSON instead of the file." }
        guard file.size == nil else { return nil }
        let isOwn = contentType == SlackListedFile.mediaType(file.mimetype) || contentType == "application/octet-stream"
        guard isPage || isJSON || contentType.isEmpty || !isOwn else { return nil }
        return "Slack lists no size for it, and the type of the answer does not show that it is the file."
    }

    /// The copy of a canvas saved before; `head` is nil when it cannot be
    /// read.
    private lazy var copy: (isUnchanged: Bool, head: Data?)? = item.saved.map { saved in
        let file = item.directory.url.appendingPathComponent(saved.name)
        let handle = try? FileHandle(forReadingFrom: file)
        return (partial.equals(file), try? handle?.read(upToCount: Self.headBytes))
    }

    private static func refused(_ error: SlackDownloadError) -> Refused {
        switch error {
        case .addressRefused:
            return Refused(reason: "Its address is not an https address at \(SlackWebClient.fileHost), the only one the "
                           + "credential is sent to, so it was not asked for.")
        case let .redirected(status):
            return Refused(reason: "Slack answered with a redirect (HTTP \(status)), which is not followed.", checksSession: true)
        case let .http(status):
            return Refused(reason: "Slack answered HTTP \(status).", checksSession: [401, 403].contains(status))
        case let .tooLarge(limit):
            return Refused(reason: "It is larger than max_file_bytes (\(limit)).")
        case .incomplete:
            return Refused(reason: "The download ended early.")
        case .encoded:
            return Refused(reason: "Slack sent it compressed, which was not asked for and is not unpacked.")
        }
    }

    /// Whether the session has to be confirmed before the canvas is saved:
    /// it changed, and has a tag that a page of Slack's own could have. In a
    /// canvas's text `<` is written `&lt;`; whether Slack puts such a tag
    /// into a canvas was not measured.
    var needsSession: Bool { hasFormOrScript && copy?.isUnchanged != true }

    private var hasFormOrScript: Bool { isCanvas && isPage && Self.hasFormOrScript(head) }

    private static func hasFormOrScript(_ head: Data) -> Bool {
        let page = String(decoding: head, as: UTF8.self).lowercased()
        return page.contains("<form") || page.contains("<script")
    }

    /// Whether a page asks for a password, or has a form that posts to an
    /// address with a part such as `signin`. Words in the text do not count.
    static func isSignInPage(_ head: Data) -> Bool {
        let page = String(decoding: head, as: UTF8.self).lowercased()
        if page.range(of: #"<input\b[^>]*\stype\s*=\s*["']?password\b"#, options: .regularExpression) != nil { return true }
        let forms = page.matches(of: /<form\b[^>]*\saction\s*=\s*["']?([^"'\s>]*)/)
        return forms.contains { form in
            form.output.1.split { "/?#&=.:".contains($0) }.contains { signInParts.contains(String($0)) }
        }
    }

    private static let signInParts: Set<String> = ["signin", "sign-in", "sign_in", "login", "log-in", "sso", "saml"]

    /// Puts the file in place, or leaves a canvas that did not change.
    func keep() throws -> (name: String, isNew: Bool, note: String?) {
        try item.directory.checkOwn()
        guard let saved = item.saved else {
            let name = SavedFileName.make(from: item.file.nameToSave, id: item.file.id,
                                          canvasExtension: isCanvas ? canvasExtension : nil)
            try partial.move(to: item.directory.url.appendingPathComponent(name), markQuarantined)
            return (name, true, isCanvas && partial.size == 0 ? "Slack sent an empty canvas; it was saved empty." : nil)
        }
        let file = item.directory.url.appendingPathComponent(saved.name)
        if isCanvas {
            if copy?.isUnchanged == true {
                item.directory.touch(saved.name)
                return (saved.name, false, nil)
            }
            if partial.size == 0 {
                item.directory.touch(saved.name)
                throw Refused(reason: "Slack sent an empty canvas; the copy saved before was kept.")
            }
        }
        // Only an empty copy is replaced by an answer of another type, which
        // then needs another extension.
        let stem = saved.name as NSString
        let name = isCanvas && stem.pathExtension.lowercased() != canvasExtension
            ? stem.deletingPathExtension + ".\(canvasExtension)" : saved.name
        let target = item.directory.url.appendingPathComponent(name)
        try partial.move(to: target, markQuarantined)
        if name != saved.name, !Self.isSameFile(file, target) { unlink(file.path) }
        return (name, true, "It replaced the copy saved before.")
    }

    /// Whether two names lead to one file, as `a.HTML` and `a.html` do on
    /// most Macs. True when it cannot be told.
    private static func isSameFile(_ one: URL, _ other: URL) -> Bool {
        var first = stat(), second = stat()
        guard lstat(one.path, &first) == 0, lstat(other.path, &second) == 0 else { return true }
        return first.st_dev == second.st_dev && first.st_ino == second.st_ino
    }

    private var canvasExtension: String { isPage ? "html" : "txt" }
}

extension SlackListedFile {
    /// A content type without its parameters; "" for none.
    static func mediaType(_ type: String?) -> String {
        (type ?? "").split(separator: ";").first.map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
    }

    /// Whether a web page is what the file should be.
    var isHTML: Bool {
        ["html", "xhtml"].contains(filetype) || ["text/html", "application/xhtml+xml"].contains(Self.mediaType(mimetype))
            || hasName(endingIn: [".html", ".htm", ".xhtml"])
    }

    /// Whether JSON is what the file should be.
    var isJSON: Bool {
        filetype == "json" || Self.mediaType(mimetype).hasSuffix("json") || hasName(endingIn: [".json", ".geojson", ".ipynb"])
    }

    private func hasName(endingIn endings: [String]) -> Bool {
        endings.contains { name?.lowercased().hasSuffix($0) == true }
    }

    /// An uploaded file's name is its file name; a canvas has only a title
    /// people know.
    var nameToSave: String {
        let names = kind == .canvas ? [title, name] : [name, title]
        return names.compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
    }
}
