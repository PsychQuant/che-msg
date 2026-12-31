import Foundation

/// The tags by which a page of Slack's own is told from a canvas (spec:
/// slack-files, "Downloads that are not the file").
///
/// The page is somebody else's, so each function reads it once, byte by
/// byte: a regular expression that looks for the end of a tag from each of
/// its beginnings needs minutes for a page of tags that never end.
extension FileDownload {
    static func hasFormOrScript(_ head: Data) -> Bool {
        let page = lowercased(head)
        return page.indices.contains { starts(page[$0...], with: form) || starts(page[$0...], with: script) }
    }

    /// Whether a page asks for a password, or has a form that posts to an
    /// address with a part such as `signin`. Words in the text do not count.
    static func isSignInPage(_ head: Data) -> Bool {
        lowercased(head).split(separator: UInt8(ascii: ">")).contains { tag in
            values(of: type, in: rest(of: tag, after: input)).contains { $0.prefix(while: isWordByte).elementsEqual(password) }
                || values(of: action, in: rest(of: tag, after: form)).contains(where: isSignInAddress)
        }
    }

    private static let form = Array("<form".utf8), script = Array("<script".utf8), input = Array("<input".utf8)
    private static let type = Array("type".utf8), action = Array("action".utf8), password = Array("password".utf8)
    private static let addressMarks = Set("/?#&=.:".utf8)
    private static let signInParts = Set(["signin", "sign-in", "sign_in", "login", "log-in", "sso", "saml"].map { Array($0.utf8) })

    private static func isSignInAddress(_ address: ArraySlice<UInt8>) -> Bool {
        address.split { addressMarks.contains($0) }.contains { signInParts.contains(Array($0)) }
    }

    private static func lowercased(_ head: Data) -> [UInt8] {
        head.map { (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains($0) ? $0 | 0x20 : $0 }
    }

    private static func starts(_ bytes: ArraySlice<UInt8>, with word: [UInt8]) -> Bool {
        bytes.first == word.first && bytes.starts(with: word)
    }

    private static func isBlank(_ byte: UInt8) -> Bool { byte == 0x20 || (0x09...0x0D).contains(byte) }

    private static func isWordByte(_ byte: UInt8) -> Bool {
        (UInt8(ascii: "a")...UInt8(ascii: "z")).contains(byte) || (UInt8(ascii: "0")...UInt8(ascii: "9")).contains(byte)
            || byte == UInt8(ascii: "_")
    }

    /// What follows the first `name`, such as `<form`, that is not only the
    /// beginning of a longer one; nothing when there is none.
    private static func rest(of tag: ArraySlice<UInt8>, after name: [UInt8]) -> ArraySlice<UInt8> {
        let start = tag.indices.first { index in
            guard starts(tag[index...], with: name) else { return false }
            let end = index + name.count
            return end == tag.endIndex || !isWordByte(tag[end])
        }
        return start.map { tag[($0 + name.count)...] } ?? []
    }

    /// The values of the attribute `name`, quoted or not. Goes on where a
    /// value ended, so that no byte is read again.
    private static func values(of name: [UInt8], in tag: ArraySlice<UInt8>) -> [ArraySlice<UInt8>] {
        var values: [ArraySlice<UInt8>] = []
        var index = tag.startIndex
        while index < tag.endIndex {
            guard isBlank(tag[index]), starts(tag[(index + 1)...], with: name) else {
                index += 1
                continue
            }
            let equals = tag[(index + 1 + name.count)...].drop(while: isBlank)
            guard equals.first == UInt8(ascii: "=") else {
                index = max(index + 1, equals.startIndex - 1)   // the blank before may begin the next attribute
                continue
            }
            var value = equals.dropFirst().drop(while: isBlank)
            if let quote = value.first, quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") { value = value.dropFirst() }
            value = value.prefix { !isBlank($0) && $0 != UInt8(ascii: "\"") && $0 != UInt8(ascii: "'") }
            values.append(value)
            index = value.endIndex
        }
        return values
    }
}
