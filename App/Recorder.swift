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

    /// Called when iOS ends the recording, for example for a phone call.
    var onInterruption: (() -> Void)?

    private var recorder: AVAudioRecorder?
    private var activity: Activity<RecordingActivity>?
    private var interruptions: Task<Void, Never>?

    static var folder: URL {
        AppGroup.container.appending(path: "Recordings", directoryHint: .isDirectory)
    }

    func start() async throws {
        guard !isRecording else { return }
        try await requestPermission()

        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.record, mode: .default)
        try session.setActive(true)

        try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
        let url = Self.folder.appending(path: "\(UUID().uuidString).m4a")
        // Whisper works at 16 kHz mono, so anything more only makes the upload bigger.
        let recorder = try AVAudioRecorder(url: url, settings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVSampleRateKey: 16_000,
            AVNumberOfChannelsKey: 1,
            AVEncoderBitRateKey: 32_000,
        ])
        guard recorder.record() else {
            try? session.setActive(false, options: .notifyOthersOnDeactivation)
            throw RecorderError.couldNotStart
        }

        let now = Date()
        self.recorder = recorder
        startedAt = now
        // iOS stops a recording that was started from the background unless
        // a Live Activity shows it.
        activity = try? Activity.request(
            attributes: RecordingActivity(),
            content: ActivityContent(state: .init(startedAt: now), staleDate: nil)
        )
        watchInterruptions()
        publishState(true)
    }

    func stop() -> Recording? {
        guard let recorder, let startedAt else { return nil }
        recorder.stop()
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        interruptions?.cancel()
        self.recorder = nil
        self.startedAt = nil
        if let activity {
            Task { await activity.end(nil, dismissalPolicy: .immediate) }
        }
        activity = nil
        publishState(false)
        return Recording(url: recorder.url, startedAt: startedAt)
    }

    /// Clears what a killed app left behind and returns its recordings.
    func recoverAfterLaunch() -> [URL] {
        guard !isRecording else { return [] }
        publishState(false)
        Task {
            for activity in Activity<RecordingActivity>.activities {
                await activity.end(nil, dismissalPolicy: .immediate)
            }
        }
        return (try? FileManager.default.contentsOfDirectory(
            at: Self.folder, includingPropertiesForKeys: nil
        )) ?? []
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

    private func publishState(_ recording: Bool) {
        RecordingState.isRecording = recording
        ControlCenter.shared.reloadControls(ofKind: RecordingState.controlKind)
    }
}
