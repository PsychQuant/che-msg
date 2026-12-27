import Darwin
import Foundation

/// Where an archive may be written. It holds other people's messages verbatim, so it stays out of git and
/// out of `.claude`, whose Markdown files Claude Code loads as instructions.
enum OutputLocation {
    struct Refusal: Error, CustomStringConvertible { let description: String }

    /// Throws unless every one of `fileNames` may be written into `directory`. Creates nothing.
    static func check(directory: String, fileNames: [String]) throws {
        let given = components(of: directory)
        if given.contains("..") { throw Refusal(description: "輸出目錄不能含有「..」。") }
        let (existing, rest) = try resolved(given)
        if (given + components(of: existing)).contains(where: { $0.lowercased() == ".claude" }) {
            throw Refusal(description: "輸出目錄不能在 .claude 裡：Claude Code 會把那裡的 Markdown 當成指令讀進去。")
        }
        let answer = try git(["rev-parse", "--show-toplevel"], in: existing)
        guard answer.code == 0 else {
            if answer.errors.contains("not a git repository") { return }
            throw Refusal(description: "不能確認輸出目錄會不會被 git 收進去：\(answer.errors)")
        }
        for name in fileNames {
            let file = ([existing == "/" ? "" : existing] + rest + [name]).joined(separator: "/")
            if try git(["check-ignore", "-q", "--", file], in: existing).code != 0 {
                throw Refusal(description: "輸出目錄在 git 工作樹 \(answer.output) 裡，而且 git 沒有忽略它。"
                    + "對話是別人的原話，請換一個目錄，或先把它加進那個 repo 的 .gitignore。")
            }
        }
    }

    /// Writes a new file that only its owner can read. Never replaces a file.
    static func write(_ text: String, to fileName: String, in directory: String) throws {
        try FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let path = directory + "/" + fileName
        let descriptor = open(path, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW, 0o600)
        guard descriptor >= 0 else { throw Refusal(description: "不能建立 \(path)：\(String(cString: strerror(errno)))") }
        let handle = FileHandle(fileDescriptor: descriptor, closeOnDealloc: true)
        try handle.write(contentsOf: Data(text.utf8))
        try handle.close()
    }

    private static func components(of path: String) -> [String] {
        path.split(separator: "/").map(String.init).filter { $0 != "." }
    }

    /// The real path of the part of the directory that exists, and the components after it.
    private static func resolved(_ components: [String]) throws -> (existing: String, rest: [String]) {
        for count in stride(from: components.count, through: 0, by: -1) {
            let descriptor = open("/" + components.prefix(count).joined(separator: "/"), O_RDONLY | O_CLOEXEC)
            if descriptor < 0 {
                if errno == ENOENT { continue }
                throw Refusal(description: "不能讀取輸出目錄的上層：\(String(cString: strerror(errno)))")
            }
            defer { close(descriptor) }
            var buffer = [CChar](repeating: 0, count: Int(MAXPATHLEN))
            guard fcntl(descriptor, F_GETPATH, &buffer) == 0 else { break }
            let path = buffer.withUnsafeBufferPointer { String(cString: $0.baseAddress!) }
            return (path, Array(components.dropFirst(count)))
        }
        throw Refusal(description: "找不到輸出目錄的位置。")
    }

    private static func git(_ arguments: [String], in directory: String) throws -> (code: Int32, output: String, errors: String) {
        // Variables such as GIT_DIR would make git answer for another repository.
        var environment = ProcessInfo.processInfo.environment.filter { !$0.key.hasPrefix("GIT_") }
        environment["LC_ALL"] = "C"
        do {
            return try Subprocess.run(
                URL(filePath: "/usr/bin/git"), ["-C", directory] + arguments, environment: environment, timeout: 30)
        } catch {
            throw Refusal(description: "不能確認輸出目錄會不會被 git 收進去：git 無法執行。")
        }
    }
}
