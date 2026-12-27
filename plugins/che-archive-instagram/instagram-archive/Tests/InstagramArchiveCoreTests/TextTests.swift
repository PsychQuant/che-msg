import Testing
@testable import InstagramArchiveCore

/// The text of made-up elements. `make(tag, attributes, style, children)` builds one; a string is a text.
@Suite struct TextTests {
    static func message(_ tree: String) -> String {
        """
        {side: "them", text: "a text of some length", nodes: function (Element, Text, box, rect) {
          function make(tag, attributes, style, children) {
            var small = tag === "img" ? rect(box.left, box.top, 16, 16) : box;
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
    ])
    func `Visible text is kept with its lines and emoji`(tree: String, texts: [String]) throws {
        #expect(try Self.texts([tree]) == texts)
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
                let attributes = ([text ? "dir: \"auto\"" : nil, hides ? "hidden: \"\"" : nil] as [String?]).compactMap(\.self)
                let children = (0..<Int.random(in: 1...3, using: &random)).map { _ in tree(depth - 1, visible && !hides, inText || text) }
                let tag = ["div", "span"].randomElement(using: &random)!
                return "make(\"\(tag)\", {\(attributes.joined(separator: ", "))}, {}, [\(children.joined(separator: ", "))])"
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
