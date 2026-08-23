import ActivityKit
import AppIntents
import DictatorKit
import Foundation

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

/// Starts or stops a recording. As an `AudioRecordingIntent` it runs in the
/// app, which iOS launches in the background if it has to. The widget
/// extension compiles this file too but never sets the handler.
struct ToggleRecordingIntent: SetValueIntent, AudioRecordingIntent {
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
