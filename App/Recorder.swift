import ActivityKit
import AVFoundation
import DictatorKit
import UIKit
import WidgetKit

enum RecorderError: LocalizedError {
    case microphoneDenied
    case permissionNeedsApp
    case couldNotStart

    var errorDescription: String? {
        switch self {
        case .microphoneDenied:
            "Dictator may not use the microphone. You can allow it in Settings."
        case .permissionNeedsApp:
            "Open Dictator once to allow the microphone."
        case .couldNotStart:
            "The recording could not be started."
        }
    }
}

@MainActor
@Observable
final class Recorder {
    struct Recording {
        let url: URL
        let startedAt: Date
    }

    private(set) var startedAt: Date?
    var isRecording: Bool { startedAt != nil }
    private(set) var levels: [SoundLevel] = .silence

    /// Called when iOS ends the recording, for example for a phone call.
    var onInterruption: (() -> Void)?

    private let capture = AudioCapture()
    private var file: URL?
    private var isBusy = false
    private var interruptions: Task<Void, Never>?
    private var meter: Task<Void, Never>?

    static var folder: URL {
        AppGroup.container.appending(path: "Recordings", directoryHint: .isDirectory)
    }

    func start() async throws {
        guard !isRecording, !isBusy else { return }
        isBusy = true
        defer { isBusy = false }
        try await requestPermission()

        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let url = Self.folder.appending(path: "\(UUID().uuidString).m4a")
        let now = Date()
        // iOS stops a recording that was started from the background unless
        // a Live Activity shows it, so the activity comes first.
        startActivity(at: now)
        do {
            try await capture.start(writingTo: url)
        } catch {
            recordingLog.error("Recording did not start: \(error, privacy: .public)")
            try? FileManager.default.removeItem(at: url)
            endActivities()
            throw error
        }
        file = url
        startedAt = now
        watchInterruptions()
        watchLevels()
        publishState(true)
    }

    func stop() async -> Recording? {
        guard let startedAt, let file, !isBusy else { return nil }
        isBusy = true
        defer { isBusy = false }
        self.startedAt = nil
        self.file = nil
        interruptions?.cancel()
        meter?.cancel()
        await capture.stop()
        endActivities()
        publishState(false)
        return Recording(url: file, startedAt: startedAt)
    }

    /// Clears what a killed app left behind. Its recordings are deleted,
    /// because an m4a file that was never closed cannot be read.
    func cleanUpAfterLaunch() {
        guard !isRecording, !isBusy else { return }
        publishState(false)
        endActivities()
        try? FileManager.default.removeItem(at: Self.folder)
    }

    private func startActivity(at date: Date) {
        do {
            _ = try Activity.request(
                attributes: RecordingActivity(),
                content: ActivityContent(state: .init(startedAt: date), staleDate: nil)
            )
        } catch {
            recordingLog.error("Live Activity did not start: \(error, privacy: .public)")
        }
    }

    /// Ends the activities that exist right now. One that starts while
    /// this is still running is left alone.
    private func endActivities() {
        let ids = Set(Activity<RecordingActivity>.activities.map(\.id))
        Task {
            for activity in Activity<RecordingActivity>.activities where ids.contains(activity.id) {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
    }

    private func requestPermission() async throws {
        switch AVAudioApplication.shared.recordPermission {
        case .granted:
            return
        case .undetermined:
            // The system prompt cannot appear over Control Center.
            guard UIApplication.shared.applicationState != .background else {
                throw RecorderError.permissionNeedsApp
            }
            guard await AVAudioApplication.requestRecordPermission() else {
                throw RecorderError.microphoneDenied
            }
        default:
            throw RecorderError.microphoneDenied
        }
    }

    private func watchInterruptions() {
        interruptions = Task { [weak self] in
            let notifications = NotificationCenter.default.notifications(
                named: AVAudioSession.interruptionNotification
            )
            for await notification in notifications {
                let raw = notification.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt
                if raw == AVAudioSession.InterruptionType.began.rawValue {
                    self?.onInterruption?()
                }
            }
        }
    }

    private func watchLevels() {
        levels = .silence
        meter = Task { [weak self, capture] in
            while !Task.isCancelled {
                let level = await capture.level()
                guard !Task.isCancelled else { return }
                self?.levels.push(level)
                try? await Task.sleep(for: .seconds(SoundLevel.interval))
            }
        }
    }

    private func publishState(_ recording: Bool) {
        RecordingState.isRecording = recording
        ControlCenter.shared.reloadControls(ofKind: RecordingState.controlKind)
    }
}

/// The audio session and the recorder can block for seconds, for example
/// while a Bluetooth route comes up, so they get their own queue.
private final class AudioCapture: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.splieth.dictator.audio")
    private var recorder: AVAudioRecorder?

    func start(writingTo url: URL) async throws {
        try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, any Error>) in
            queue.async {
                continuation.resume(with: Result { try self.startOnQueue(writingTo: url) })
            }
        }
    }

    /// How loud the last moment was, from 0 for silence to 1.
    func level() async -> Float {
        await withCheckedContinuation { continuation in
            queue.async {
                guard let recorder = self.recorder else {
                    continuation.resume(returning: 0)
                    return
                }
                recorder.updateMeters()
                // Speech sits between about -50 and 0 dB.
                let decibels = recorder.averagePower(forChannel: 0)
                continuation.resume(returning: max(0, min(1, (decibels + 50) / 50)))
            }
        }
    }

    func stop() async {
        await withCheckedContinuation { continuation in
            queue.async {
                self.recorder?.stop()
                self.recorder = nil
                try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
                continuation.resume()
            }
        }
    }

    private func startOnQueue(writingTo url: URL) throws {
        let session = AVAudioSession.sharedInstance()
        do {
            try session.setCategory(.record, mode: .default)
            try session.setActive(true)
        } catch {
            // From the background iOS only activates a session that mixes
            // with other audio. In the foreground the plain one is better,
            // because it pauses music instead of recording it.
            try session.setCategory(.playAndRecord, mode: .default, options: .mixWithOthers)
            try session.setActive(true)
        }
        // Whisper works at 16 kHz mono, so anything more only makes the upload bigger.
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
        ])
        recorder.isMeteringEnabled = true
        guard recorder.record() else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw RecorderError.couldNotStart
        }
        self.recorder = recorder
    }
}
