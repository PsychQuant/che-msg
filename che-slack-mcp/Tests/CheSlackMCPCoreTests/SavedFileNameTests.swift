import Foundation
import Testing
@testable import CheSlackMCPCore

/// spec: slack-files, "Names of saved files".
@Suite("Names of saved files")
struct SavedFileNameTests {
    // spectra-scenario: slack-files / A name from Slack / names given and names written
    @Test("spec: the id is always in the name, and what a file system or a reader could trip over is not", arguments: [
        ("image.png", "image-F1.png"),
        ("../../etc/passwd", "_.._etc_passwd-F1"),
        ("a/b\\c:d.txt", "a_b_c_d-F1.txt"),
        (".hidden", "hidden-F1"),
        ("...", "file-F1"),
        ("", "file-F1"),
        ("  \n\t ", "file-F1"),
        (".png", "png-F1"),
        ("CON", "CON-F1"),
        (".\u{0308}zshrc", "zshrc-F1"),
        (".\u{FE0F}zshrc", "zshrc-F1"),
        ("\u{0338}. .\u{20DD}x", "x-F1"),
        ("-rf", "_rf-F1"),
        (".--help.txt", "_-help-F1.txt"),
        ("evil\u{202E}gnp.exe", "evilgnp-F1.exe"),
        ("a\u{0000}b\u{200B}c\u{2028}.txt", "abc-F1.txt"),
        ("archive.tar.gz", "archive.tar-F1.gz"),
        ("v1.2", "v1.2-F1"),
        ("name.with space", "name.with space-F1"),
        ("dot at end.", "dot at end-F1"),
        ("x-F9.png", "x-F9-F1.png"),
        ("cafe\u{0301}.txt", "caf\u{00E9}-F1.txt"),
        ("報告.pdf", "報告-F1.pdf"),
    ])
    func names(given: String, written: String) {
        let name = SavedFileName.make(from: given, id: "F1")
        #expect(Array(name.unicodeScalars) == Array(written.unicodeScalars), "\(name)")
        #expect(SavedFileName.id(in: name) == "F1")
    }

    @Test("a long name is cut between characters and keeps its id and extension")
    func long() {
        let family = "👨‍👩‍👧‍👦"
        for given in [String(repeating: "報", count: 300), String(repeating: "a", count: 300),
                      String(repeating: family, count: 60), "a" + String(repeating: "\u{0301}", count: 400)] {
            let name = SavedFileName.make(from: given + ".pdf", id: "F0123456789")
            #expect(name.utf8.count <= SavedFileName.maxBytes)
            #expect(name.hasSuffix("-F0123456789.pdf"))
            #expect(!name.unicodeScalars.contains("\u{FFFD}"))
        }
        #expect(SavedFileName.make(from: String(repeating: "報", count: 300), id: "F1").dropLast(3).allSatisfy { $0 == "報" })
    }

    @Test("the extension of a canvas is given, not read from its title")
    func canvas() {
        #expect(SavedFileName.make(from: "Plan.v2 final.doc", id: "F1", canvasExtension: "html") == "Plan.v2 final.doc-F1.html")
        #expect(SavedFileName.make(from: "Plan", id: "F1", canvasExtension: "") == "Plan-F1")
    }

    @Test("names that hold no id at their end are nobody's", arguments: ["a.png", "F1.png", "a-F1.b.c", "a-f1.png", ".save-F1.tmp", "a-.png"])
    func foreign(name: String) {
        #expect(SavedFileName.id(in: name) == nil)
    }
}
