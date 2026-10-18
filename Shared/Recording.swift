import ActivityKit
import AppIntents
import DictatorKit
import Foundation
import OSLog

struct RecordingActivity: ActivityAttributes {
    struct ContentState: Codable, Hashable {
        var startedAt: Date
    }
}

/// What the Control Center toggle shows. The app writes it, the widget
/// extension reads it.
enum RecordingState {
    static let controlKind = "com.splieth.dictator.record"

    static var isRecording: Bool {
        get { AppGroup.defaults.bool(forKey: "recording") }
        set { AppGroup.defaults.set(newValue, forKey: "recording") }
    }
}

/// Starts or stops a recording. iOS performs a `LiveActivityIntent` in
/// the app, which it launches in the background if it has to. Without that
/// conformance the intent runs in the widget extension, which compiles this
/// file too but never sets the handler.
struct ToggleRecordingIntent: SetValueIntent, AudioRecordingIntent, LiveActivityIntent {
    static let title: LocalizedStringResource = "Record a dictation"

    @Parameter(title: "Recording")
    var value: Bool

    init() {}

    init(value: Bool) {
        self.value = value
    }

    @MainActor
    func perform() async throws -> some IntentResult {
        try await RecordingBridge.setRecording?(value)
        return .result()
    }
}

@MainActor
enum RecordingBridge {
    static var setRecording: ((Bool) async throws -> Void)?
}

let recordingLog = Logger(subsystem: "com.splieth.dictator", category: "recording")
