import GestureCore

/// The words after a command: options with their values, and the rest.
struct Arguments {
    private var words: [String]

    init(_ words: [String]) {
        // "--app=Finder" is "--app Finder".
        self.words = words.flatMap { word -> [String] in
            guard word.hasPrefix("--"), let split = word.firstIndex(of: "=") else { return [word] }
            return [String(word[..<split]), String(word[word.index(after: split)...])]
        }
    }

    /// Takes an option without a value.
    mutating func flag(_ name: String) -> Bool {
        guard let index = words.firstIndex(of: "--" + name) else { return false }
        words.remove(at: index)
        return true
    }

    /// Takes an option and its value.
    mutating func option(_ name: String) throws -> String? {
        guard let index = words.firstIndex(of: "--" + name) else { return nil }
        guard index + 1 < words.count else { throw GestureError("--\(name) needs a value.") }
        let value = words[index + 1]
        words.removeSubrange(index...(index + 1))
        return value
    }

    /// Takes an option whose value can be left out. Nil without the option.
    mutating func optionalValue(_ name: String, isValue: (String) -> Bool) -> String?? {
        guard let index = words.firstIndex(of: "--" + name) else { return nil }
        words.remove(at: index)
        guard index < words.count, isValue(words[index]) else { return .some(nil) }
        return words.remove(at: index)
    }

    /// Takes the actions, in the order they are written.
    mutating func actions() throws -> [Action] {
        var actions: [Action] = []
        var index = 0
        while index < words.count {
            guard words[index].hasPrefix("--"), let kind = Action.Kind(rawValue: String(words[index].dropFirst(2))) else {
                index += 1
                continue
            }
            if kind == .nothing {
                actions.append(.nothing)
                words.remove(at: index)
                continue
            }
            guard index + 1 < words.count else { throw GestureError("--\(kind.rawValue) needs a value.") }
            actions.append(try Action(kind: kind, value: words[index + 1]))
            words.removeSubrange(index...(index + 1))
        }
        return actions
    }

    /// Takes the first of the words that are left.
    mutating func next() throws -> String? {
        guard let first = words.first else { return nil }
        guard !first.hasPrefix("--") else { throw GestureError("There is no option \(first) here. See: gesture help") }
        return words.removeFirst()
    }

    /// Takes all words that are left, as one text.
    mutating func rest() throws -> String {
        var rest: [String] = []
        while let word = try next() { rest.append(word) }
        return rest.joined(separator: " ")
    }

    func finish() throws {
        guard let word = words.first else { return }
        throw GestureError("\"\(word)\" isn't expected here. See: gesture help")
    }
}
