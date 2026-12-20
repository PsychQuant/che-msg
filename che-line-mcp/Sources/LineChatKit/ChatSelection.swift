import Foundation
import LineLocalReader

protocol ChatNavigator: AnyObject {
    func check() throws
    func selected() throws -> String?
    func validatePair(original: String, target: String) throws
    func select(_ title: String, from expected: String) throws
}

enum ChatSelection {
    static func visit<T>(_ target: String?, via navigator: any ChatNavigator,
                         read: () throws -> T) throws -> T {
        try navigator.check()
        let original = try navigator.selected()
        guard let target, target != original else {
            let value = try read()
            try navigator.check()
            guard try navigator.selected() == original else { throw ReadFailure("view_changed") }
            return value
        }
        guard let original, ChatWindow.validTitle(original), ChatWindow.validTitle(target) else {
            throw ReadFailure("chat_title_unavailable")
        }
        try navigator.validatePair(original: original, target: target)
        try navigator.check()
        try navigator.select(target, from: original)
        guard try navigator.selected() == target else { throw ReadFailure("view_changed") }
        let attempt = Result { try read() }
        // A human selection or foreground change wins. In particular,
        // never press the old row after the user has moved to a third chat.
        try navigator.check()
        guard try navigator.selected() == target else { throw ReadFailure("view_changed") }
        do {
            try navigator.select(original, from: target)
            guard try navigator.selected() == original else { throw ReadFailure("restore_unconfirmed") }
        } catch {
            try navigator.check()
            throw ReadFailure("restore_unconfirmed")
        }
        try navigator.check()
        return try attempt.get()
    }
}
