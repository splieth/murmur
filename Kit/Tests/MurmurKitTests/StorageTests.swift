import Foundation
import Testing
@testable import MurmurKit

@Suite struct JobQueueTests {
    @Test func addCopiesTheAudio() throws {
        let directory = temporaryDirectory()
        let queue = JobQueue(root: directory.appending(path: "Queue"))
        let audio = audioFile(in: directory, name: "Voice.OPUS")

        let job = try queue.add(audio: audio, source: .shared, title: "Voice")

        #expect(job.audioFileName == "audio.opus")
        #expect(job.state == .waiting)
        #expect(FileManager.default.fileExists(atPath: audio.path))
        #expect(try Data(contentsOf: queue.audioURL(for: job)) == Data("audio".utf8))
        #expect(queue.job(job.id) == job)
    }

    @Test func remembersContactAndTagsForTheTranscript() throws {
        let directory = temporaryDirectory()
        let queue = JobQueue(root: directory.appending(path: "Queue"))
        let audio = audioFile(in: directory)

        let plain = try queue.add(audio: audio, source: .recording)
        let labelled = try queue.add(audio: audio, source: .shared, metadata: Metadata(contact: "Anna"))
        #expect(queue.metadata(for: plain).isEmpty)
        #expect(queue.metadata(for: labelled) == Metadata(contact: "Anna"))

        try queue.setMetadata(Metadata(tags: ["todo"]), for: plain)
        #expect(queue.metadata(for: plain) == Metadata(tags: ["todo"]))
        #expect(queue.job(plain.id)?.state == .waiting)
    }

    @Test func addCanMoveTheAudio() throws {
        let directory = temporaryDirectory()
        let queue = JobQueue(root: directory.appending(path: "Queue"))
        let audio = audioFile(in: directory)

        try queue.add(audio: audio, source: .recording, move: true)

        #expect(!FileManager.default.fileExists(atPath: audio.path))
    }

    @Test func addLeavesNothingBehindWhenTheAudioIsMissing() {
        let directory = temporaryDirectory()
        let queue = JobQueue(root: directory.appending(path: "Queue"))

        #expect(throws: (any Error).self) {
            try queue.add(audio: directory.appending(path: "missing.m4a"), source: .recording)
        }
        #expect(queue.jobs().isEmpty)
    }

    @Test func listsOldestFirstAndKeepsChanges() throws {
        let directory = temporaryDirectory()
        let queue = JobQueue(root: directory.appending(path: "Queue"))
        let audio = audioFile(in: directory)
        let later = try queue.add(audio: audio, source: .recording, createdAt: Date(timeIntervalSince1970: 200))
        var earlier = try queue.add(audio: audio, source: .recording, createdAt: Date(timeIntervalSince1970: 100))

        earlier.state = .failed(Failure(message: "offline", retryable: true))
        earlier.attempts = 2
        try queue.update(earlier)

        #expect(queue.jobs() == [earlier, later])

        queue.remove(earlier.id)
        #expect(queue.jobs() == [later])
    }
}

@Suite struct TranscriptStoreTests {
    let berlin = TimeZone(identifier: "Europe/Berlin")!
    // 2026-12-06 22:51:07 in Berlin
    let date = Date(timeIntervalSince1970: 1_796_593_867)

    @Test func namesFilesAfterTheRecordingTime() throws {
        let store = TranscriptStore(directory: temporaryDirectory().appending(path: "Transcripts"))
        let url = try store.save("Hallo Anna", date: date, timeZone: berlin)
        #expect(url.lastPathComponent == "2026-12-06 22.51.07.md")
        #expect(try String(contentsOf: url, encoding: .utf8) == "Hallo Anna\n")
    }

    @Test func putsACleanedTitleBehindTheTime() throws {
        let store = TranscriptStore(directory: temporaryDirectory())
        let url = try store.save("x", date: date, title: " PTT-2026/12:06\nWA0001 ", timeZone: berlin)
        #expect(url.lastPathComponent == "2026-12-06 22.51.07 PTT-2026 12 06 WA0001.md")
    }

    @Test func neverOverwrites() throws {
        let store = TranscriptStore(directory: temporaryDirectory())
        try store.save("first", date: date, timeZone: berlin)
        let second = try store.save("second", date: date, timeZone: berlin)
        #expect(second.lastPathComponent == "2026-12-06 22.51.07 (2).md")
    }

    @Test func listsNewestFirstAndReadsBack() throws {
        let store = TranscriptStore(directory: temporaryDirectory())
        try store.save("old", date: date, timeZone: berlin)
        try store.save("new", date: date.addingTimeInterval(3600), timeZone: berlin)
        try Data().write(to: store.directory.appending(path: "notes.txt"))

        let list = store.list()
        #expect(list.map(\.name) == ["2026-12-06 23.51.07", "2026-12-06 22.51.07"])
        #expect(try store.text(of: list[0]) == "new")

        try store.delete(list[0])
        #expect(store.list().map(\.name) == ["2026-12-06 22.51.07"])
    }

    @Test func readsDateAndTitleBackFromTheFileName() throws {
        let store = TranscriptStore(directory: temporaryDirectory())
        let plain = Transcript(url: try store.save("x", date: date, timeZone: berlin), timeZone: berlin)
        let shared = Transcript(url: try store.save("x", date: date, title: "Voice (1)", timeZone: berlin), timeZone: berlin)
        let twin = Transcript(url: try store.save("x", date: date, timeZone: berlin), timeZone: berlin)

        #expect(plain.date == date)
        #expect(plain.title == nil)
        #expect(shared.date == date)
        #expect(shared.title == "Voice (1)")
        #expect(twin.name.hasSuffix("(2)"))
        #expect(twin.date == date)
        #expect(twin.title == nil)
    }

    @Test func renamedFilesHaveNoDate() {
        let renamed = Transcript(url: URL(fileURLWithPath: "/tmp/Shopping list.md"), timeZone: berlin)
        #expect(renamed.date == nil)
        #expect(renamed.title == nil)
        #expect(renamed.name == "Shopping list")
    }

    @Test func keepsContactAndTagsInTheFile() throws {
        let store = TranscriptStore(directory: temporaryDirectory())
        let url = try store.save(
            "Hallo", date: date, metadata: Metadata(contact: "Anna Example", tags: ["work"]), timeZone: berlin
        )
        let transcript = Transcript(url: url)

        #expect(try String(contentsOf: url, encoding: .utf8).hasPrefix("---\ncontact: Anna Example\n"))
        #expect(try store.text(of: transcript) == "Hallo")
        #expect(try store.read(transcript).metadata == Metadata(contact: "Anna Example", tags: ["work"]))
    }

    @Test func changingMetadataLeavesTheRestAlone() throws {
        let store = TranscriptStore(directory: temporaryDirectory())
        let url = try store.save("Hallo", date: date, timeZone: berlin)
        try "---\nproject: Kitchen\n---\nHallo\n".write(to: url, atomically: true, encoding: .utf8)
        let transcript = Transcript(url: url)

        try store.setMetadata(Metadata(tags: ["todo"]), for: transcript)
        #expect(try String(contentsOf: url, encoding: .utf8) == "---\ntags:\n  - todo\nproject: Kitchen\n---\nHallo\n")

        try store.setMetadata(Metadata(), for: transcript)
        #expect(try String(contentsOf: url, encoding: .utf8) == "---\nproject: Kitchen\n---\nHallo\n")
    }

    @Test func removingEverythingLeavesPlainText() throws {
        let store = TranscriptStore(directory: temporaryDirectory())
        let url = try store.save("Hallo", date: date, metadata: Metadata(tags: ["todo"]), timeZone: berlin)

        try store.setMetadata(Metadata(), for: Transcript(url: url))

        #expect(try String(contentsOf: url, encoding: .utf8) == "Hallo\n")
    }
}
