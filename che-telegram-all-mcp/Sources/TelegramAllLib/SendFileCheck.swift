import Foundation

/// Why a path given to `send_document` or `send_photo` was refused
/// (PsychQuant/che-msg#116). The raw values are the reasons the tools report.
public enum SendFileRejection: String, Sendable {
    case notAbsolute = "not absolute"
    case notFound = "not found"
    case notARegularFile = "not a regular file"
    case inProtectedDirectory = "in a protected directory"
    case notAnImage = "not an image"
    case protectedFile = "protected file"
}

/// The first path of a call that did not pass, and why. Nothing of the call
/// is sent.
public struct SendFileCheckError: LocalizedError, Equatable, Sendable {
    public let path: String
    public let reason: SendFileRejection

    public init(path: String, reason: SendFileRejection) {
        self.path = path
        self.reason = reason
    }

    /// `<reason>: <path>`, as the tools report it.
    public var errorDescription: String? { "\(reason.rawValue): \(path)" }
}

/// A path that passed the check: `path` as given, `resolvedPath` with every
/// symlink resolved, and the size of the regular file it names.
public struct CheckedFile: Equatable, Sendable {
    public let path: String
    public let resolvedPath: String
    public let byteCount: Int64
}

public enum SendFileCheck {
    /// The protected directories, relative to the home directory: the
    /// server's data directory (it holds the TDLib database), the credential
    /// directories (#116 decision 7, with `~/.config` widened from
    /// `~/.config/gh`) and the browser data directories (#131). With
    /// `GH_CONFIG_DIR` they are a closed list; nothing is added by similarity.
    static let protectedHomeDirectories = [
        "Library/Application Support/che-telegram-all-mcp",
        ".ssh", ".gnupg", ".aws", ".kube", ".docker",
        "Library/Keychains", ".config",
        ".config/gh",   // on its own as well: it can be a link to a place outside ~/.config
        "Library/Cookies", "Library/Safari",
        "Library/Application Support/Google/Chrome", "Library/Application Support/Firefox",
        "Library/Containers/com.apple.Safari",
        "Library/Application Support/BraveSoftware", "Library/Application Support/Microsoft Edge",
        "Library/Application Support/Arc", "Library/Application Support/Chromium",
        "Library/Application Support/Vivaldi", "Library/Application Support/com.operasoftware.Opera",
    ]

    /// The protected files, relative to the home directory (#131): credential
    /// files that sit directly in it. A closed list.
    static let protectedHomeFiles = [".netrc", ".git-credentials", ".npmrc", ".pypirc"]

    /// The protected directories for `home` and `environment`, each with its
    /// own symlinks resolved on its longest existing prefix (a directory that
    /// does not exist is compared by what it would resolve to).
    static func protectedDirectories(home: String, environment: [String: String]) -> [String] {
        let directories = protectedHomeDirectories.map { home + "/" + $0 } + [ghConfigDirectory(environment)].compactMap { $0 }
        return directories.map { resolvedOnLongestExistingPrefix($0) ?? $0 }
    }

    /// The protected directories this process knows from its environment and another one may not: launchd starts the
    /// sync process without the session's variables, so the server names them in the call (#216).
    public static func sessionProtectedDirectories(
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String] {
        ghConfigDirectory(environment).map { [resolvedOnLongestExistingPrefix($0) ?? $0] } ?? []
    }

    private static func ghConfigDirectory(_ environment: [String: String]) -> String? {
        guard let gh = environment["GH_CONFIG_DIR"], !gh.isEmpty else { return nil }
        return ScalarPath.isAbsolute(gh) ? gh : FileManager.default.currentDirectoryPath + "/" + gh
    }

    /// Checks every entry of `paths`, in order, and returns them as checked
    /// files, or throws for the first entry that is not an absolute path to an
    /// existing regular file outside the protected directories, other than the
    /// protected files, and without a protected name. Nothing is read from the
    /// files. `alsoProtected` can only forbid more: it is added to the rules above.
    public static func check(
        _ paths: [String],
        alsoProtected: [String] = [],
        home: String = NSHomeDirectory(),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> [CheckedFile] {
        let protected = protectedDirectories(home: home, environment: environment)
            + alsoProtected.map { resolvedOnLongestExistingPrefix($0) ?? $0 }
        let identities = Set(protected.compactMap(fileIdentity))
        let files = protectedHomeFiles.map { home + "/" + $0 }.map { resolvedOnLongestExistingPrefix($0) ?? $0 }
        let fileIdentities = Set(files.compactMap(fileIdentity))
        return try paths.map {
            try checkOne($0, protected: protected, identities: identities, files: files, fileIdentities: fileIdentities)
        }
    }

    private static func checkOne(_ path: String, protected: [String], identities: Set<FileIdentity>,
                                 files: [String], fileIdentities: Set<FileIdentity>) throws -> CheckedFile {
        guard ScalarPath.isAbsolute(path), !path.unicodeScalars.contains("\0") else {
            throw SendFileCheckError(path: path, reason: .notAbsolute)
        }
        guard let resolved = resolvedRealPath(path) else {
            throw SendFileCheckError(path: path, reason: .notFound)
        }
        if protected.contains(where: { isInsideOrEqualIgnoringCase(resolved, directory: $0) })
            || hasAncestor(of: resolved, in: identities) {
            throw SendFileCheckError(path: path, reason: .inProtectedDirectory)
        }
        if files.contains(where: { isSameIgnoringCase(resolved, $0) })
            || fileIdentity(resolved).map(fileIdentities.contains) == true
            || isProtectedFileName(path) || isProtectedFileName(resolved) {
            throw SendFileCheckError(path: path, reason: .protectedFile)
        }
        var info = stat()
        guard stat(resolved, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw SendFileCheckError(path: path, reason: .notARegularFile)
        }
        return CheckedFile(path: path, resolvedPath: resolved, byteCount: Int64(info.st_size))
    }

    /// Whether the last component of `path` is `.env` or begins with
    /// `.env.`, without regard to letter case (#131): the one protected name
    /// that is matched wherever the file is. By scalar: a mark after the last
    /// dot is one Character with it, which `hasPrefix` does not match.
    static func isProtectedFileName(_ path: String) -> Bool {
        guard let name = ScalarPath.components(of: path).last?.lowercased() else { return false }
        return name == ".env" || name.unicodeScalars.starts(with: ".env.".unicodeScalars)
    }

    /// Whether `a` and `b` name the same path, compared component by
    /// component and without regard to letter case.
    static func isSameIgnoringCase(_ a: String, _ b: String) -> Bool {
        ScalarPath.components(of: a).map { $0.lowercased() } == ScalarPath.components(of: b).map { $0.lowercased() }
    }

    /// Whether `path` is `directory` or lies inside it, compared component by
    /// component and without regard to letter case.
    static func isInsideOrEqualIgnoringCase(_ path: String, directory: String) -> Bool {
        let pathComponents = ScalarPath.components(of: path).map { $0.lowercased() }
        let directoryComponents = ScalarPath.components(of: directory).map { $0.lowercased() }
        return pathComponents.count >= directoryComponents.count
            && zip(pathComponents, directoryComponents).allSatisfy { ScalarPath.same($0, $1) }
    }

    /// A directory's identity: the same directory reached through another
    /// name (an APFS firmlink such as `/System/Volumes/Data/Users/...`, a
    /// mount alias) has the same device and inode.
    struct FileIdentity: Hashable {
        let device: dev_t
        let inode: ino_t
    }

    static func fileIdentity(_ path: String) -> FileIdentity? {
        var info = stat()
        guard stat(path, &info) == 0 else { return nil }
        return FileIdentity(device: info.st_dev, inode: info.st_ino)
    }

    /// Whether `path` or one of its ancestor directories has an identity in
    /// `identities`.
    static func hasAncestor(of path: String, in identities: Set<FileIdentity>) -> Bool {
        guard !identities.isEmpty else { return false }
        var components = ScalarPath.components(of: path)
        while !components.isEmpty {
            if let identity = fileIdentity("/" + components.joined(separator: "/")), identities.contains(identity) {
                return true
            }
            components.removeLast()
        }
        return false
    }

    private static func resolvedRealPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
