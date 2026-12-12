import Foundation

/// What a transcript carries besides its text: who it is from and its tags.
public struct Metadata: Codable, Sendable, Equatable {
    public var contact: String? {
        didSet { contact = contact.flatMap(Self.clean) }
    }

    public private(set) var tags: [String] = []

    public init(contact: String? = nil, tags: [String] = []) {
        self.contact = contact.flatMap(Self.clean)
        for tag in tags { add(tag: tag) }
    }

    public var isEmpty: Bool { contact == nil && tags.isEmpty }

    /// Tags that differ only in upper and lower case are the same tag.
    public func has(tag: String) -> Bool {
        tags.contains { Self.same($0, tag) }
    }

    /// Adds a tag unless the transcript has it already. If the tag is in use
    /// elsewhere under another spelling, pass those in `known` and the
    /// existing spelling wins.
    public mutating func add(tag: String, known: [String] = []) {
        guard let tag = Self.clean(tag), !has(tag: tag) else { return }
        tags.append(known.first { Self.same($0, tag) } ?? tag)
    }

    public mutating func remove(tag: String) {
        tags.removeAll { Self.same($0, tag) }
    }

    /// Splits what somebody typed into tags. Commas separate them, and a
    /// leading # is dropped.
    public static func tags(in input: String) -> [String] {
        input.split(separator: ",").compactMap { clean(String($0)) }
    }

    static func same(_ a: String, _ b: String) -> Bool {
        a.caseInsensitiveCompare(b) == .orderedSame
    }

    private static func clean(_ value: String) -> String? {
        var value = value.split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while value.hasPrefix("#") { value.removeFirst() }
        value = value.trimmingCharacters(in: .whitespaces)
        return value.isEmpty ? nil : value
    }
}

extension Collection where Element == Metadata {
    /// Every tag in use, the most used first.
    public var tagsByUse: [String] {
        var counts: [(tag: String, count: Int)] = []
        for tag in flatMap(\.tags) {
            if let index = counts.firstIndex(where: { Metadata.same($0.tag, tag) }) {
                counts[index].count += 1
            } else {
                counts.append((tag, 1))
            }
        }
        return counts
            .sorted { ($0.count, $1.tag.lowercased()) > ($1.count, $0.tag.lowercased()) }
            .map(\.tag)
    }

    /// Every contact in use, by name.
    public var contacts: [String] {
        Set(compactMap(\.contact)).sorted { $0.localizedCaseInsensitiveCompare($1) == .orderedAscending }
    }
}
