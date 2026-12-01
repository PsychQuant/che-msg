import Foundation

/// Why a path given to `send_document` or `send_photo` was refused
/// (PsychQuant/che-msg#116). The raw values are the reasons the tools report.
public enum SendFileRejection: String, Sendable {
    case notAbsolute = "not absolute"
    case notFound = "not found"
    case notARegularFile = "not a regular file"
    case inProtectedDirectory = "in a protected directory"
    case notAnImage = "not an image"
}

/// The first path of a call that did not pass, and why. Nothing of the call
/// is sent.
public struct SendFileCheckError: Error, Equatable, Sendable {
    public let path: String
    public let reason: SendFileRejection

    public init(path: String, reason: SendFileRejection) {
        self.path = path
        self.reason = reason
    }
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
    /// server's data directory (it holds the TDLib database), then the
    /// credential directories. With `GH_CONFIG_DIR` they are the closed list
    /// of decision 7 on #116; nothing is added by similarity.
    static let protectedHomeDirectories = [
        "Library/Application Support/che-telegram-all-mcp",
        ".ssh", ".gnupg", ".aws", ".kube", ".docker",
        "Library/Keychains", ".config/gh",
    ]

    /// The protected directories for `home` and `environment`, each with its
    /// own symlinks resolved on its longest existing prefix (a directory that
    /// does not exist is compared by what it would resolve to).
    static func protectedDirectories(home: String, environment: [String: String]) -> [String] {
        var directories = protectedHomeDirectories.map { home + "/" + $0 }
        if let gh = environment["GH_CONFIG_DIR"], !gh.isEmpty {
            directories.append(ScalarPath.isAbsolute(gh) ? gh : FileManager.default.currentDirectoryPath + "/" + gh)
        }
        return directories.map { resolvedOnLongestExistingPrefix($0) ?? $0 }
    }

    /// Checks every entry of `paths`, in order, and returns them as checked
    /// files, or throws for the first entry that is not an absolute path to an
    /// existing regular file outside the protected directories. Nothing is
    /// read from the files.
    public static func check(
        _ paths: [String],
        home: String = NSHomeDirectory(),
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) throws -> [CheckedFile] {
        let protected = protectedDirectories(home: home, environment: environment)
        return try paths.map { try checkOne($0, protected: protected) }
    }

    private static func checkOne(_ path: String, protected: [String]) throws -> CheckedFile {
        guard ScalarPath.isAbsolute(path), !path.unicodeScalars.contains("\0") else {
            throw SendFileCheckError(path: path, reason: .notAbsolute)
        }
        guard let resolved = resolvedRealPath(path) else {
            throw SendFileCheckError(path: path, reason: .notFound)
        }
        if protected.contains(where: { isInsideOrEqualIgnoringCase(resolved, directory: $0) }) {
            throw SendFileCheckError(path: path, reason: .inProtectedDirectory)
        }
        var info = stat()
        guard stat(resolved, &info) == 0, (info.st_mode & S_IFMT) == S_IFREG else {
            throw SendFileCheckError(path: path, reason: .notARegularFile)
        }
        return CheckedFile(path: path, resolvedPath: resolved, byteCount: Int64(info.st_size))
    }

    /// Whether `path` is `directory` or lies inside it, compared component by
    /// component and without regard to letter case.
    static func isInsideOrEqualIgnoringCase(_ path: String, directory: String) -> Bool {
        let pathComponents = ScalarPath.components(of: path).map { $0.lowercased() }
        let directoryComponents = ScalarPath.components(of: directory).map { $0.lowercased() }
        return pathComponents.count >= directoryComponents.count
            && zip(pathComponents, directoryComponents).allSatisfy { ScalarPath.same($0, $1) }
    }

    private static func resolvedRealPath(_ path: String) -> String? {
        guard let resolved = realpath(path, nil) else { return nil }
        defer { free(resolved) }
        return String(cString: resolved)
    }
}
