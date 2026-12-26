import Foundation
import LineLocalReader

protocol ChatNavigator: AnyObject {
    func check() throws
    func selected() throws -> String?
    func validatePair(original: String, target: String) throws
    func select(_ title: String, from expected: String) throws
}

/// The press opened another chat than the one asked for. A row's title does
/// not always say where the name ends, so only the header can tell.
struct OtherChatOpened: Error {
    let title: String
}

/// Reads the header after a press on the row titled `label`, until it has
/// named the same chat twice in a row.
struct SelectionWatch {
    enum Step: Equatable { case waiting, opened, other(String) }

    let expected: String
    let title: String
    let label: String
    private var last: String?
    private var count = 0

    init(expected: String, title: String, label: String) {
        self.expected = expected
        self.title = title
        self.label = label
    }

    mutating func observe(_ current: String?) throws -> Step {
        guard let current else {
            last = nil
            count = 0
            return .waiting
        }
        // A chat whose name the pressed row does not start with is the
        // user's own selection.
        guard current == expected || current == title || label.hasPrefix(current + ", ")
        else { throw ReadFailure("view_changed") }
        count = current == last ? count + 1 : 1
        last = current
        guard count >= 2, current != expected else { return .waiting }
        return current == title ? .opened : .other(current)
    }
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
        do {
            try navigator.select(target, from: original)
        } catch let opened as OtherChatOpened {
            try restore(original, from: opened.title, via: navigator)
            throw ReadFailure("other_chat_opened")
        }
        guard try navigator.selected() == target else { throw ReadFailure("view_changed") }
        let attempt = Result { try read() }
        // A human selection or foreground change wins. In particular,
        // never press the old row after the user has moved to a third chat.
        try navigator.check()
        guard try navigator.selected() == target else { throw ReadFailure("view_changed") }
        try restore(original, from: target, via: navigator)
        return try attempt.get()
    }

    private static func restore(_ original: String, from current: String, via navigator: any ChatNavigator) throws {
        do {
            try navigator.select(original, from: current)
            guard try navigator.selected() == original else { throw ReadFailure("restore_unconfirmed") }
        } catch {
            try navigator.check()
            throw ReadFailure("restore_unconfirmed")
        }
        try navigator.check()
    }
}
