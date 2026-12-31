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
    private var isPage: Bool { contentType == "text/html" }

    func run(_ client: SlackWebClient, _ credential: SlackCredential) async throws {
        do {
            _ = try await client.downloadFile(from: item.address, maxBytes: maxBytes, credential: credential, began: { type in
                contentType = (type ?? "").split(separator: ";").first
                    .map { $0.trimmingCharacters(in: .whitespaces).lowercased() } ?? ""
                if isPage, !isCanvas, !item.file.isHTML {
                    throw Refused(reason: "Slack answered with a web page instead of the file.", checksSession: true)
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
        }
    }

    /// Whether a canvas has a tag that a page of Slack's own could have. In
    /// a canvas's text `<` is written `&lt;`; whether Slack puts such a tag
    /// into a canvas was not measured, so the session decides.
    var hasFormOrScript: Bool {
        guard isCanvas, isPage else { return false }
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
        guard let saved = item.saved else {
            let name = SavedFileName.make(from: item.file.nameToSave, id: item.file.id,
                                          canvasExtension: isCanvas ? canvasExtension : nil)
            try partial.move(to: item.directory.url.appendingPathComponent(name), markQuarantined)
            return (name, true, isCanvas && partial.size == 0 ? "Slack sent an empty canvas; it was saved empty." : nil)
        }
        let file = item.directory.url.appendingPathComponent(saved.name)
        if isCanvas {
            if partial.equals(file) {
                item.directory.touch(saved.name)
                return (saved.name, false, nil)
            }
            if partial.size == 0 {
                item.directory.touch(saved.name)
                throw Refused(reason: "Slack sent an empty canvas; the copy saved before was kept.")
            }
        }
        try partial.move(to: file, markQuarantined)
        return (saved.name, true, "It replaced the copy saved before.")
    }

    private var canvasExtension: String {
        switch contentType {
        case "text/html": return "html"
        case "text/plain": return "txt"
        case "text/markdown": return "md"
        default: return ""
        }
    }
}

extension SlackListedFile {
    /// Whether HTML is what the file should be.
    var isHTML: Bool {
        filetype == "html" || mimetype?.hasPrefix("text/html") == true
            || [".html", ".htm"].contains { name?.lowercased().hasSuffix($0) == true }
    }

    /// An uploaded file's name is its file name; a canvas has only a title
    /// people know.
    var nameToSave: String {
        let names = kind == .canvas ? [title, name] : [name, title]
        return names.compactMap { $0 }.first { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty } ?? ""
    }
}
