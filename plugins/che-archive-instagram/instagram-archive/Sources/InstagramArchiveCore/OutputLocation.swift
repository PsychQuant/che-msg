import Darwin
import Foundation

/// The directory an archive is written into. It holds other people's messages verbatim, so it stays out of
/// git and out of `.claude`, whose Markdown files Claude Code loads as instructions.
///
/// The directory is opened once, when it is accepted, and written through that descriptor. A path that leads
/// somewhere else by the time the conversation has been read therefore cannot redirect the file.
final class OutputLocation {
    struct Refusal: Error, CustomStringConvertible { let description: String }

    private let directory: String
    private let fileNames: [String]
    private let descriptor: Int32
    /// Holds the text until it is whole. Its name is checked like the others, so git ignores it too.
    private let partialName: String

    /// Accepts the directory for files with these names, or throws. Creates it when it is not there yet.
    init(_ directory: String, fileNames: [String]) throws {
        self.directory = directory
        partialName = (fileNames.first.map { ($0 as NSString).deletingPathExtension } ?? "archive") + ".partial.md"
        self.fileNames = fileNames + [partialName]
        try Self.check(directory: directory, fileNames: self.fileNames)
        try FileManager.default.createDirectory(
            atPath: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        descriptor = open(directory, O_RDONLY | O_DIRECTORY | O_CLOEXEC)
        guard descriptor >= 0 else { throw Self.refusal("不能開啟輸出目錄") }
        // The path can have changed between the check and the opening.
        try checkAgain()
        // Whether a private file can be made here is better known before the reading than after it.
        try makePartial(holding: "")
        unlinkat(descriptor, partialName, 0)
    }

    deinit { if descriptor >= 0 { close(descriptor) } }

    /// Writes a new file that only its owner can read, whole or not at all. Never replaces a file.
    func publish(_ text: String, as fileName: String) throws {
        try checkAgain()
        try makePartial(holding: text)
        do {
            try checkAgain()
            guard renameatx_np(descriptor, partialName, descriptor, fileName, UInt32(RENAME_EXCL)) == 0 else {
                throw Self.refusal("不能建立 \(directory)/\(fileName)")
            }
        } catch {
            unlinkat(descriptor, partialName, 0)
            throw error
        }
    }

    /// Throws unless the path still leads to the opened directory and that directory may still be used.
    private func checkAgain() throws {
        var (now, opened) = (stat(), stat())
        guard stat(directory, &now) == 0, fstat(descriptor, &opened) == 0,
              now.st_dev == opened.st_dev, now.st_ino == opened.st_ino
        else { throw Refusal(description: "輸出目錄在讀取期間換成了另一個，所以沒有寫入。") }
        try Self.check(directory: directory, fileNames: fileNames)
    }

    private func makePartial(holding text: String) throws {
        let file = openat(descriptor, partialName, O_WRONLY | O_CREAT | O_EXCL | O_NOFOLLOW | O_CLOEXEC, 0o600)
        guard file >= 0 else { throw Self.refusal("不能在輸出目錄建立檔案") }
        let handle = FileHandle(fileDescriptor: file, closeOnDealloc: true)
        do {
            try Self.dropInheritedPermissions(of: file)
            try handle.write(contentsOf: Data(text.utf8))
            try handle.synchronize()
            try handle.close()
        } catch {
            unlinkat(descriptor, partialName, 0)
            throw error
        }
    }

    /// A directory can hand down an access list that lets others read the file whatever its mode says.
    private static func dropInheritedPermissions(of file: Int32) throws {
        func hasEntries() -> Bool {
            // No list, or a disk that has none; anything else is not taken for the absence of one.
            guard let list = acl_get_fd_np(file, ACL_TYPE_EXTENDED) else { return ![ENOENT, ENOTSUP, EOPNOTSUPP].contains(errno) }
            acl_free(UnsafeMutableRawPointer(list))
            return true
        }
        guard hasEntries() else { return }
        if let empty = acl_init(0) {
            defer { acl_free(UnsafeMutableRawPointer(empty)) }
            acl_set_fd_np(file, empty, ACL_TYPE_EXTENDED)
        }
        if hasEntries() { throw Refusal(description: "輸出目錄會讓其他人讀到新的檔案，而且不能取消。請換一個目錄。") }
    }

    private static func refusal(_ what: String) -> Refusal {
        Refusal(description: "\(what)：\(String(cString: strerror(errno)))")
    }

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
        // A disk mounted inside a work tree belongs to it: git add takes files from it.
        environment["GIT_DISCOVERY_ACROSS_FILESYSTEM"] = "1"
        do {
            return try Subprocess.run(
                URL(filePath: "/usr/bin/git"), ["-C", directory] + arguments, environment: environment, timeout: 30)
        } catch {
            throw Refusal(description: "不能確認輸出目錄會不會被 git 收進去：git 無法執行。")
        }
    }
}
