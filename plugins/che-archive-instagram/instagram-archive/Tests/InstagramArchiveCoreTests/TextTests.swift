import Testing
@testable import InstagramArchiveCore

/// The text of made-up elements. `make(tag, attributes, style, children)` builds one; a string is a text.
@Suite struct TextTests {
    static func message(_ tree: String) -> String {
        """
        {side: "them", text: "a text of some length", nodes: function (Element, Text, box, rect) {
          function make(tag, attributes, style, children) {
            var small = attributes.box ? rect.apply(null, attributes.box) : tag === "img" ? rect(box.left, box.top, 16, 16) : box;
            var made = new Element(tag, attributes, small, children.map(function (child) {
              return typeof child === "string" ? new Text(child) : child;
            }));
            made.style = style;
            return made;
          }
          return [\(tree)];
        }}
        """
    }

    static func texts(_ trees: [String]) throws -> [String] {
        let page = try FakePage(messages: trees.map(message), "{card: false}")
        return try #require(try page.read().items).filter { $0.kind == .text }.map(\.text)
    }

    // spectra-scenario: instagram-archive / A section is read / the text of an element
    @Test(arguments: [
        ("""
         make("div", {dir: "auto"}, {}, [make("span", {}, {}, ["see "]), make("span", {dir: "auto"}, {}, ["this"]),
           make("span", {}, {}, [" now"])])
         """, ["see this now"]),
        (#"make("div", {dir: "auto"}, {}, [make("div", {dir: "auto"}, {}, ["one"]), make("div", {dir: "auto"}, {}, ["two"])])"#,
         ["one", "two"]),
        ("""
         make("div", {dir: "auto"}, {}, ["first", make("div", {}, {}, [make("img", {alt: "👍"}, {}, []), "second"]),
           make("span", {hidden: ""}, {}, ["hidden"])])
         """, ["first\n👍second"]),
        ("""
         make("div", {dir: "auto"}, {}, [make("img", {alt: "👍"}, {}, []), make("span", {}, {visibility: "hidden"}, ["hidden"]),
           make("span", {}, {}, ["a\\n   b"]), make("br", {}, {}, []), make("span", {}, {whiteSpace: "pre-wrap"}, ["c\\n  d"])])
         """, ["👍a b\nc\n  d"]),
        (#"make("div", {dir: "auto"}, {}, [make("img", {alt: "👍"}, {}, []), make("span", {dir: "auto"}, {}, ["ok"])])"#, ["👍ok"]),
        (#"make("div", {dir: "auto"}, {}, [make("span", {hidden: ""}, {}, ["hidden"]), make("span", {dir: "auto"}, {}, ["ok"])])"#, ["ok"]),
        (#"make("div", {dir: "auto"}, {whiteSpace: "pre-wrap"}, ["  one\n two  "])"#, ["  one\n two  "]),
        (#"make("div", {dir: "auto"}, {whiteSpace: "pre-wrap"}, ["  \n "])"#, []),
        (#"make("div", {dir: "auto"}, {}, [" one ", make("div", {}, {}, [" two "]), make("br", {}, {}, [])])"#, ["one\ntwo"]),
        (#"make("div", {dir: "auto"}, {display: "contents"}, ["see ", make("span", {dir: "auto"}, {}, ["this"])])"#, ["see this"]),
    ])
    func `Visible text is kept with its lines and emoji`(tree: String, texts: [String]) throws {
        #expect(try Self.texts([tree]) == texts)
    }

    // spectra-scenario: instagram-archive / A section is read / an element without a box
    @Test func `An element without a box is where its text is`() throws {
        let page = try FakePage(messages: [Self.message("""
            make("div", {dir: "auto"}, {display: "contents"}, [
              make("span", {box: [460, 200, 100, 20]}, {}, ["see "]), make("span", {box: [560, 220, 80, 30]}, {}, ["this"]),
              make("span", {box: [0, 0, 900, 900]}, {visibility: "hidden"}, ["hidden"])])
            """)], "{card: false}")
        let item = try #require(try page.read().items?.first)
        #expect(item.text == "see this")
        #expect([item.y, item.height, item.width, item.dl, item.dr] == [100, 50, 180, 60, 560])
    }

    // spectra-scenario: instagram-archive / A section is read / what is not visible
    @Test(arguments: [
        (#"make("a", {href: "https://example.com/a"}, {visibility: "hidden"}, [])"#, 0),
        (#"make("a", {href: "https://example.com/a"}, {}, [])"#, 1),
        (#"make("a", {href: "https://example.com/a"}, {visibility: "hidden"}, [make("span", {dir: "auto"}, {visibility: "visible"}, ["a"])])"#, 2),
        (#"make("img", {alt: "a picture", box: [460, 200, 200, 100]}, {visibility: "hidden"}, [])"#, 0),
        (#"make("img", {alt: "a picture", box: [460, 200, 200, 100]}, {}, [])"#, 1),
        (#"make("img", {alt: "👍"}, {visibility: "hidden"}, [])"#, 0),
    ])
    func `A link or picture that cannot be seen is not read`(tree: String, count: Int) throws {
        let page = try FakePage(messages: [Self.message(tree), #"{side: "me", text: "ok"}"#], "{card: false, buttons: false}")
        #expect(try page.read().items?.count == count + 1)
    }

    // spectra-scenario: instagram-archive / A section is read / a picture of an emoji
    @Test(arguments: [("👍", ["👍"]), ("❤️", ["❤️"]), ("🇯🇵👩‍👩‍👧", ["🇯🇵👩‍👩‍👧"]), ("1️⃣", ["1️⃣"]), ("", []), ("12", []), ("12👍", []), ("photo of someone 👍", [])])
    func `An emoji that stands alone is a text`(alt: String, texts: [String]) throws {
        let picture = #"make("div", {}, {}, [make("img", {alt: "\#(alt)"}, {}, [])])"#
        #expect(try Self.texts([picture, #"make("div", {dir: "auto"}, {}, ["ok"])"#]) == ["ok"] + texts)
    }

    /// Random trees of elements (seed 129): every visible word is given exactly once, and no hidden one.
    // spectra-scenario: instagram-archive / A section is read / random elements
    @Test func `Every visible word is read once`() throws {
        var random = SeededGenerator(seed: 129)
        for round in 0..<400 {
            var words: [(word: String, visible: Bool)] = []
            func tree(_ depth: Int, _ visible: Bool, _ inText: Bool) -> String {
                if depth == 0 || Int.random(in: 0..<4, using: &random) == 0 {
                    words.append(("w\(words.count)w", visible))
                    let word = words.last!.word
                    let node = Bool.random(using: &random) ? "\"\(word)\"" : "make(\"img\", {alt: \"\(word)\"}, {}, [])"
                    return inText ? node : "make(\"span\", {dir: \"auto\"}, {}, [\(node)])"
                }
                let hides = Int.random(in: 0..<6, using: &random) == 0
                let text = Int.random(in: 0..<3, using: &random) == 0
                let style = Int.random(in: 0..<5, using: &random) == 0 ? "{display: \"contents\"}" : "{}"
                let attributes = ([text ? "dir: \"auto\"" : nil, hides ? "hidden: \"\"" : nil] as [String?]).compactMap(\.self)
                let children = (0..<Int.random(in: 1...3, using: &random)).map { _ in tree(depth - 1, visible && !hides, inText || text) }
                let tag = ["div", "span"].randomElement(using: &random)!
                return "make(\"\(tag)\", {\(attributes.joined(separator: ", "))}, \(style), [\(children.joined(separator: ", "))])"
            }
            let made = tree(4, true, false)
            let read = try Self.texts([made]).joined(separator: "|")
            for (word, visible) in words {
                let times = read.components(separatedBy: word).count - 1
                try #require(times == (visible ? 1 : 0), "round \(round): \(word) in \(read)\n\(made)")
            }
        }
    }
}

/// SplitMix64, so that a failing input can be made again.
struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64
    init(seed: UInt64) { state = seed }

    mutating func next() -> UInt64 {
        state &+= 0x9E37_79B9_7F4A_7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
        z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
        return z ^ (z >> 31)
    }
}
