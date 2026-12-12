import Foundation

/// The content of a transcript file. Contact and tags sit in a YAML front
/// matter block, the way Obsidian and similar tools read them:
///
///     ---
///     contact: Anna Example
///     tags:
///       - shopping
///     ---
///     The text.
///
/// A file without contact and tags has no such block.
struct Document: Equatable {
    var metadata = Metadata()
    /// Front matter lines that are not Murmur's. They are written back as
    /// they were found.
    var other: [String] = []
    var text = ""

    init(metadata: Metadata = Metadata(), text: String) {
        self.metadata = metadata
        self.text = text
    }

    init(content: String) {
        let lines = content.components(separatedBy: "\n").map { line in
            line.hasSuffix("\r") ? String(line.dropLast()) : line
        }
        guard Self.isFence(lines.first),
              let end = lines.dropFirst().firstIndex(where: Self.isFence)
        else {
            text = content.trimmingCharacters(in: .whitespacesAndNewlines)
            return
        }

        var contact: String?
        var tags: [String] = []
        var inTags = false
        for line in lines[1..<end] {
            if inTags, let item = Self.listItem(line) {
                tags.append(item)
                continue
            }
            inTags = false
            if let value = Self.value(of: "contact", in: line) {
                contact = Self.unquote(value)
            } else if let value = Self.value(of: "tags", in: line) {
                if value.isEmpty {
                    inTags = true
                } else {
                    tags += Self.inlineList(value)
                }
            } else {
                other.append(line)
            }
        }
        metadata = Metadata(contact: contact, tags: tags)
        text = lines[(end + 1)...].joined(separator: "\n").trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var content: String {
        var head: [String] = []
        if let contact = metadata.contact {
            head.append("contact: \(Self.scalar(contact))")
        }
        if !metadata.tags.isEmpty {
            head.append("tags:")
            head += metadata.tags.map { "  - \(Self.scalar($0))" }
        }
        if other.contains(where: { !$0.trimmingCharacters(in: .whitespaces).isEmpty }) {
            head += other
        }
        guard !head.isEmpty else { return text + "\n" }
        return (["---"] + head + ["---", text]).joined(separator: "\n") + "\n"
    }

    // MARK: Reading

    private static func isFence(_ line: String?) -> Bool {
        line?.trimmingCharacters(in: .whitespaces) == "---" && line?.hasPrefix("---") == true
    }

    /// The value after `key:` when the line sets that key at the top level.
    private static func value(of key: String, in line: String) -> String? {
        guard line.hasPrefix("\(key):") else { return nil }
        return line.dropFirst(key.count + 1).trimmingCharacters(in: .whitespaces)
    }

    private static func listItem(_ line: String) -> String? {
        let trimmed = line.trimmingCharacters(in: .whitespaces)
        guard trimmed.hasPrefix("- ") else { return nil }
        return unquote(String(trimmed.dropFirst(2)))
    }

    /// `[a, "b, c"]`, or a bare `a, b`.
    private static func inlineList(_ value: String) -> [String] {
        var inner = Substring(value)
        if inner.hasPrefix("["), inner.hasSuffix("]") {
            inner = inner.dropFirst().dropLast()
        }
        var items: [String] = []
        var current = ""
        var quote: Character?
        for character in inner {
            if let open = quote {
                current.append(character)
                if character == open { quote = nil }
            } else if character == "\"" || character == "'" {
                quote = character
                current.append(character)
            } else if character == "," {
                items.append(current)
                current = ""
            } else {
                current.append(character)
            }
        }
        items.append(current)
        return items.map(unquote).filter { !$0.isEmpty }
    }

    private static func unquote(_ value: String) -> String {
        let value = value.trimmingCharacters(in: .whitespaces)
        guard value.count >= 2, let first = value.first, first == value.last else { return value }
        let inner = String(value.dropFirst().dropLast())
        switch first {
        case "\"":
            return inner.replacingOccurrences(of: "\\\"", with: "\"").replacingOccurrences(of: "\\\\", with: "\\")
        case "'":
            return inner.replacingOccurrences(of: "''", with: "'")
        default:
            return value
        }
    }

    // MARK: Writing

    /// Plain where YAML reads the value back as the same string, quoted
    /// everywhere else.
    private static func scalar(_ value: String) -> String {
        let reserved = ["true", "false", "yes", "no", "on", "off", "null"]
        let special = CharacterSet(charactersIn: "\"'\\[]{},#&*!|>%@`")
        let isPlain = value.first?.isLetter == true
            && value.rangeOfCharacter(from: special) == nil
            && !value.contains(": ")
            && !value.hasSuffix(":")
            && !reserved.contains(value.lowercased())
        guard !isPlain else { return value }
        let escaped = value.replacingOccurrences(of: "\\", with: "\\\\").replacingOccurrences(of: "\"", with: "\\\"")
        return "\"\(escaped)\""
    }
}
