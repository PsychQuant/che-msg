import Foundation

/// The conversation in a Safari tab, reached through `safari-browser js`. Every call names the profile and
/// the conversation, so that it cannot reach another tab or another person's profile.
struct SafariPage: ConversationPage {
    let executable: URL
    let profile: String
    let thread: String
    let script: PageScript

    func reply(to request: PageRequest) throws -> PageReply {
        let directory = FileManager.default.temporaryDirectory.appending(path: "instagram-archive-\(UUID().uuidString)")
        try FileManager.default.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? FileManager.default.removeItem(at: directory) }
        let file = directory.appending(path: "page.js")
        try script.expression(for: request).write(to: file, atomically: true, encoding: .utf8)

        let result = try Subprocess.run(
            executable,
            ["js", "--file", file.path, "--profile", profile, "--url", "instagram.com/direct/t/\(thread)"],
            timeout: 120)
        // Other lines can list the tabs that are open.
        let shown = result.errors.split(separator: "\n").filter { $0.hasPrefix("Error:") || $0.contains("BLOCKING DIALOG") }
        guard result.code == 0, shown.isEmpty else {
            throw PageError.safariBrowser(shown.isEmpty ? "結束碼 \(result.code)" : shown.joined(separator: "\n"))
        }
        return try PageScript.decode(result.output)
    }

    /// `safari-browser` in one of the absolute directories of `path`.
    static func executable(in path: String) -> URL? {
        path.split(separator: ":").filter { $0.hasPrefix("/") }
            .map { URL(filePath: String($0)).appending(path: "safari-browser") }
            .first { FileManager.default.isExecutableFile(atPath: $0.path) }
    }
}
