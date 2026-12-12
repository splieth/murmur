import Foundation

public struct Transcript: Identifiable, Sendable, Hashable {
    public let url: URL
    /// When the recording was made, read from the file name.
    public let date: Date?
    /// What follows the time in the file name: the name of a shared file.
    public let title: String?

    public var id: URL { url }
    public var name: String { url.deletingPathExtension().lastPathComponent }

    public init(url: URL, timeZone: TimeZone = .current) {
        self.url = url
        let name = url.deletingPathExtension().lastPathComponent
        let stamp = String(name.prefix(TranscriptStore.stampFormat.count))
        date = TranscriptStore.stampFormatter(timeZone).date(from: stamp)
        guard date != nil else {
            title = nil
            return
        }
        let rest = name.dropFirst(stamp.count).trimmingCharacters(in: .whitespaces)
        // save() appends "(2)" when two transcripts share a name.
        title = rest.isEmpty || rest.wholeMatch(of: /\(\d+\)/) != nil ? nil : rest
    }
}

/// A folder with one Markdown file per transcript. The file name starts
/// with the time of the recording, so sorting by name sorts by time.
public struct TranscriptStore: Sendable {
    public let directory: URL

    public init(directory: URL) {
        self.directory = directory
    }

    @discardableResult
    public func save(
        _ text: String,
        date: Date,
        title: String? = nil,
        metadata: Metadata = Metadata(),
        timeZone: TimeZone = .current
    ) throws -> URL {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let base = Self.fileName(date: date, title: title, timeZone: timeZone)
        var url = directory.appending(path: "\(base).md")
        var counter = 2
        while FileManager.default.fileExists(atPath: url.path) {
            url = directory.appending(path: "\(base) (\(counter)).md")
            counter += 1
        }
        let document = Document(metadata: metadata, text: text)
        try coordinate(writingTo: url) { target in
            try Data(document.content.utf8).write(to: target, options: .atomic)
        }
        return url
    }

    /// Newest first.
    public func list() -> [Transcript] {
        let files = (try? FileManager.default.contentsOfDirectory(
            at: directory, includingPropertiesForKeys: nil, options: .skipsHiddenFiles
        )) ?? []
        return files
            .filter { $0.pathExtension == "md" }
            .sorted { $0.lastPathComponent > $1.lastPathComponent }
            .map { Transcript(url: $0) }
    }

    /// The text and what is attached to it. Blocks while iCloud downloads a
    /// file that is not on the device.
    public func read(_ transcript: Transcript) throws -> (text: String, metadata: Metadata) {
        var result = Result<String, any Error>.success("")
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(readingItemAt: transcript.url, error: &coordinationError) { source in
            result = Result { try String(contentsOf: source, encoding: .utf8) }
        }
        if let coordinationError { throw coordinationError }
        let document = Document(content: try result.get())
        return (document.text, document.metadata)
    }

    /// The text without the front matter.
    public func text(of transcript: Transcript) throws -> String {
        try read(transcript).text
    }

    /// Replaces contact and tags. The text and any front matter lines that
    /// are not Murmur's stay as they are.
    public func setMetadata(_ metadata: Metadata, for transcript: Transcript) throws {
        try coordinate(writingTo: transcript.url) { target in
            var document = Document(content: try String(contentsOf: target, encoding: .utf8))
            document.metadata = metadata
            try Data(document.content.utf8).write(to: target, options: .atomic)
        }
    }

    public func delete(_ transcript: Transcript) throws {
        try coordinate(writingTo: transcript.url, options: .forDeleting) { target in
            try FileManager.default.removeItem(at: target)
        }
    }

    static let stampFormat = "yyyy-MM-dd HH.mm.ss"

    static func stampFormatter(_ timeZone: TimeZone) -> DateFormatter {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        formatter.dateFormat = stampFormat
        return formatter
    }

    static func fileName(date: Date, title: String?, timeZone: TimeZone) -> String {
        let stamp = stampFormatter(timeZone).string(from: date)
        guard let title = title.map(clean), !title.isEmpty else { return stamp }
        return "\(stamp) \(title)"
    }

    private static func clean(_ title: String) -> String {
        let forbidden = CharacterSet(charactersIn: "/\\:").union(.controlCharacters).union(.newlines)
        let cleaned = title.components(separatedBy: forbidden).joined(separator: " ")
            .split(separator: " ").joined(separator: " ")
        return String(cleaned.prefix(60)).trimmingCharacters(in: .whitespaces)
    }

    private func coordinate(
        writingTo url: URL,
        options: NSFileCoordinator.WritingOptions = [],
        _ body: (URL) throws -> Void
    ) throws {
        var bodyError: (any Error)?
        var coordinationError: NSError?
        NSFileCoordinator().coordinate(writingItemAt: url, options: options, error: &coordinationError) { target in
            do { try body(target) } catch { bodyError = error }
        }
        if let error = coordinationError ?? bodyError { throw error }
    }
}
