import Foundation

/// The launchd user agent that runs the resident sync process at login and starts it again when it ends
/// (telegram-sync-process, PsychQuant/che-msg#62): `telegram-all sync install`, `uninstall` and `status`.
///
/// Its property list is the only file this writes, and the only one it removes. `launchctl`, the directory, the
/// sleeps and the output are given, so that tests load and unload nothing.
public struct SyncAgent {
    public static let label = "io.github.psychquant.che-telegram-all-mcp.sync"
    /// Seconds launchd waits after SIGTERM before it kills the process; its default is 20. See `SyncProcess.requestGrace`.
    static let exitTimeout = 40
    /// How long an agent that was told to end is waited for: longer than launchd itself waits.
    static let unloadTimeout: TimeInterval = Double(exitTimeout) + 5

    /// Runs `launchctl` with these arguments and returns its status and what it said.
    public typealias Launchctl = ([String]) throws -> (status: Int32, output: String)

    /// Why a command did not do what it was asked to.
    struct Failure: LocalizedError, Equatable {
        let errorDescription: String?
        init(_ message: String) { errorDescription = message }
    }

    /// What there is at the place of the property list.
    enum Installed: Equatable {
        case nothing
        /// The file `install` wrote, and the executable it names.
        case ours(executable: String)
        case foreign
    }

    let file: URL
    let log: URL
    private let domain: String
    private let launchctl: Launchctl
    private let sleep: (TimeInterval) async -> Void
    private let say: (String) -> Void

    private var service: String { domain + "/" + Self.label }

    public init(directory: URL, log: URL, uid: uid_t, launchctl: @escaping Launchctl,
                sleep: @escaping (TimeInterval) async -> Void, say: @escaping (String) -> Void) {
        file = directory.appendingPathComponent(Self.label + ".plist")
        self.log = log
        domain = "gui/\(uid)"
        self.launchctl = launchctl
        self.sleep = sleep
        self.say = say
    }

    // MARK: - Property list

    /// The agent's property list. It depends on nothing but its arguments, so no credential can get into it.
    static func propertyList(executable: String, log: String) throws -> Data {
        try PropertyListSerialization.data(fromPropertyList: [
            "Label": label,
            "ProgramArguments": [executable, "sync", "run"],
            "RunAtLoad": true,
            "KeepAlive": true,
            "ExitTimeOut": exitTimeout,
            // The process says there why it waits or needs a login; launchd drops it without a file.
            "StandardErrorPath": log,
        ] as [String: Any], format: .xml, options: 0)
    }

    func installed() -> Installed {
        guard let type = try? FileManager.default.attributesOfItem(atPath: file.path)[.type] as? FileAttributeType else {
            return .nothing
        }
        guard type == .typeRegular, let data = try? Data(contentsOf: file),
              let list = try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any],
              list["Label"] as? String == Self.label, let program = list["ProgramArguments"] as? [String],
              program.count == 3, Array(program.dropFirst()) == ["sync", "run"] else { return .foreign }
        return .ours(executable: program[0])
    }

    // MARK: - Install

    /// Why an agent must not name the executable at `path`: a build or the system can remove the file, and the agent
    /// would then fail at every login. The path a symbolic link leads to counts too.
    static func reasonNotToRun(_ path: String) -> String? {
        guard path.hasPrefix("/") else { return "\(path) is not an absolute path" }
        let paths = [path, URL(fileURLWithPath: path).resolvingSymlinksInPath().path]
        if paths.contains(where: { !Set($0.split(separator: "/")).isDisjoint(with: [".build", "DerivedData"]) }) {
            return "\(path) is in a build directory, or a link into one, where the next build replaces or removes it"
        }
        let temporary = ["/tmp/", "/private/tmp/", "/var/folders/", "/private/var/folders/"]
        if paths.contains(where: { temporary.contains(where: $0.hasPrefix) }) {
            return "\(path) is in a directory for temporary files, or a link into one, which the system empties"
        }
        return nil
    }

    /// Writes the agent for `executable` and loads it. Refuses, without a change, when the executable can disappear,
    /// when `checkLogin` throws, or when somebody else's file is in the way.
    public func install(executable: String, checkLogin: () async throws -> Void) async throws {
        if let reason = Self.reasonNotToRun(executable) {
            throw Failure("nothing was installed: \(reason). Copy telegram-all to a directory that stays, "
                + "such as ~/bin, and run sync install from there.")
        }
        if installed() == .foreign { throw foreignFile }
        try await checkLogin()

        let data = try Self.propertyList(executable: executable, log: log.path)
        let isLoaded = try isLoaded()
        if isLoaded { say("The sync process is already installed: it is unloaded first, and started again below.") }
        say("Writing \(file.path), a launchd user agent that runs \(executable) sync run at every login "
            + "and again whenever it ends. It holds no credential. What the process reports goes to \(log.path).")
        say("Loading it into launchd, which starts the sync process now.")

        if isLoaded { try await unload() }
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: file, options: .atomic)
        // launchd loads no property list that others can write.
        try FileManager.default.setAttributes([.posixPermissions: 0o644], ofItemAtPath: file.path)
        let loading = try launchctl(["bootstrap", domain, file.path])
        guard loading.status == 0 else {
            try FileManager.default.removeItem(at: file)
            throw Failure("launchd did not load the agent, so its file was removed again and nothing is installed. "
                + said(loading))
        }
        say("Installed. telegram-all sync status shows how it is doing, and telegram-all sync uninstall removes it.")
    }

    // MARK: - Uninstall

    /// Unloads the agent and then removes its property list, and nothing else.
    public func uninstall() async throws {
        let installed = installed()
        if installed == .foreign { throw foreignFile }
        let isLoaded = try isLoaded()
        guard isLoaded || installed != .nothing else {
            return say("The sync process is not installed: there is no \(file.path), and launchd has not loaded it.")
        }
        if isLoaded { say("Unloading the sync process from launchd; closing TDLib can take up to \(Self.exitTimeout) seconds.") }
        if installed != .nothing { say("Removing \(file.path).") }
        if isLoaded { try await unload() }
        if installed != .nothing { try FileManager.default.removeItem(at: file) }
        say("Uninstalled. TDLib's database and the login are unchanged, and so is the log \(log.path), if there is one.")
    }

    // MARK: - launchd

    /// Only the exit status counts: the text of `launchctl print` is not made for programs.
    func isLoaded() throws -> Bool { try launchctl(["print", service]).status == 0 }

    /// Tells the agent to end and waits until launchd no longer has it. The status of `bootout` does not count: it
    /// fails while the process still closes TDLib.
    private func unload() async throws {
        let told = try launchctl(["bootout", service])
        var waited: TimeInterval = 0
        while try isLoaded() {
            guard waited < Self.unloadTimeout else {
                throw Failure("the sync process did not end within \(Int(Self.unloadTimeout)) seconds, so "
                    + "\(file.path) was left as it is. " + said(told))
            }
            await sleep(0.5)
            waited += 0.5
        }
    }

    private func said(_ result: (status: Int32, output: String)) -> String {
        "launchctl (status \(result.status)): \(result.output.trimmingCharacters(in: .whitespacesAndNewlines))"
    }

    private var foreignFile: Failure {
        Failure("\(file.path) is there, but telegram-all sync install did not write it, so it and launchd were left as they are.")
    }
}
