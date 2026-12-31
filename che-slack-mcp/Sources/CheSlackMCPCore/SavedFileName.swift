import Foundation

/// The name a Slack file is saved under: `<name>-<file id>.<extension>`,
/// always with the id (spec: slack-files, "Names of saved files"). The id
/// keeps files of one name apart, also where letter case or Unicode form
/// does not, and a later run finds the file by it even when it was renamed
/// in Slack.
enum SavedFileName {
    /// Below the 255 bytes a file name can have, with room for what a sync
    /// service adds.
    static let maxBytes = 200
    private static let maxExtensionBytes = 16

    /// `given` is other people's text. `canvasExtension` replaces the
    /// extension of a canvas, whose title has none; "" for none.
    static func make(from given: String, id: String, canvasExtension: String? = nil) -> String {
        var stem = cleaned(given)
        var ext = canvasExtension ?? ""
        if canvasExtension == nil, let dot = stem.lastIndex(of: "."), isExtension(stem[stem.index(after: dot)...]) {
            ext = String(stem[stem.index(after: dot)...])
            stem = String(stem[..<dot])
        }
        let ending = "-\(id)" + (ext.isEmpty ? "" : ".\(ext)")
        stem = trimmedEnd(cut(stem, to: maxBytes - ending.utf8.count))
        return (stem.isEmpty ? "file" : stem) + ending
    }

    /// The file id at the end of a name `make` wrote; nil for another name.
    static func id(in name: String) -> String? {
        guard !name.hasPrefix("."), let dash = name.lastIndex(of: "-") else { return nil }
        let parts = name[name.index(after: dash)...].split(separator: ".", omittingEmptySubsequences: false)
        guard (1...2).contains(parts.count), ToolArguments.isSlackID(String(parts[0])) else { return nil }
        return String(parts[0])
    }

    /// Without path separators, control, format (bidirectional marks among
    /// them), separator and unassigned characters, leading dots and
    /// combining marks and outer spaces. A leading `-`, which a command
    /// would read as an option, becomes `_`.
    private static func cleaned(_ given: String) -> String {
        var kept = String.UnicodeScalarView()
        for scalar in given.precomposedStringWithCanonicalMapping.unicodeScalars {
            switch scalar.properties.generalCategory {
            case .control, .format, .lineSeparator, .paragraphSeparator, .surrogate, .privateUse, .unassigned: continue
            default: kept.append("/\\:".unicodeScalars.contains(scalar) ? "_" : scalar)
            }
        }
        // Scalar by scalar: a dot with a combining mark is one Character,
        // but still hides the file.
        var name = String.UnicodeScalarView(kept.drop(while: isDroppedAtStart))
        if name.first == "-" { name.replaceSubrange(...name.startIndex, with: CollectionOfOne("_")) }
        return trimmedEnd(String(name))
    }

    private static func isDroppedAtStart(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.properties.generalCategory {
        case .nonspacingMark, .spacingMark, .enclosingMark: true
        default: scalar == "." || scalar.properties.isWhitespace
        }
    }

    private static func trimmedEnd(_ text: String) -> String {
        var text = text
        while let last = text.last, last == "." || last.isWhitespace { text.removeLast() }
        return text
    }

    /// 1 to 16 ASCII letters and digits with a letter among them, so that
    /// `v1.2` has no extension.
    private static func isExtension(_ text: Substring) -> Bool {
        (1...maxExtensionBytes).contains(text.utf8.count)
            && text.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber) } && text.contains(where: \.isLetter)
    }

    /// As many whole characters as fit in `bytes` of UTF-8.
    private static func cut(_ text: String, to bytes: Int) -> String {
        var left = bytes
        return String(text.prefix { character in
            left -= character.utf8.count
            return left >= 0
        })
    }
}
