import Foundation

/// What makes two spellings the same alias (capability telegram-chat-cache; PsychQuant/che-msg#100).
public enum AliasKey {
    /// `text` without whitespace, letter case or character width. The order of its words is kept: finding a
    /// name with the last name first is the search's part (`ChatNameMatch`), not the cache's. By scalar, as
    /// there: a space followed by a combining mark is one Character that is no whitespace.
    public static func of(_ text: String) -> String {
        String(String.UnicodeScalarView(text.unicodeScalars.filter { !$0.properties.isWhitespace }))
            .folding(options: [.caseInsensitive, .widthInsensitive], locale: nil)
    }
}
