import ActivityKit
import AppIntents
import SwiftUI
import WidgetKit

@main
struct DictatorWidgets: WidgetBundle {
    var body: some Widget {
        RecordControl()
        RecordingLiveActivity()
    }
}

struct RecordControl: ControlWidget {
    var body: some ControlWidgetConfiguration {
        StaticControlConfiguration(kind: RecordingState.controlKind, provider: Provider()) { isRecording in
            ControlWidgetToggle("Dictate", isOn: isRecording, action: ToggleRecordingIntent()) { isOn in
                Label(isOn ? "Recording" : "Dictate", systemImage: isOn ? "stop.fill" : "mic.fill")
            }
            .tint(.red)
        }
        .displayName("Dictate")
        .description("Record something and have it transcribed.")
    }

    struct Provider: ControlValueProvider {
        var previewValue: Bool { false }

        func currentValue() async throws -> Bool {
            RecordingState.isRecording
        }
    }
}

struct RecordingLiveActivity: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: RecordingActivity.self) { context in
            HStack(spacing: 12) {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.red)
                Text("Recording")
                Spacer()
                Timer(since: context.state.startedAt)
                StopButton()
            }
            .padding()
        } dynamicIsland: { context in
            DynamicIsland {
                DynamicIslandExpandedRegion(.leading) {
                    Label("Recording", systemImage: "mic.fill")
                        .foregroundStyle(.red)
                }
                DynamicIslandExpandedRegion(.trailing) {
                    Timer(since: context.state.startedAt)
                }
                DynamicIslandExpandedRegion(.bottom) {
                    StopButton()
                }
            } compactLeading: {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.red)
            } compactTrailing: {
                Timer(since: context.state.startedAt)
                    .frame(maxWidth: 48)
            } minimal: {
                Image(systemName: "mic.fill")
                    .foregroundStyle(.red)
            }
        }
    }
}

private struct Timer: View {
    let since: Date

    var body: some View {
        Text(since, style: .timer)
            .monospacedDigit()
            .multilineTextAlignment(.trailing)
    }
}

private struct StopButton: View {
    var body: some View {
        Button(intent: ToggleRecordingIntent(value: false)) {
            Label("Stop", systemImage: "stop.fill")
        }
        .tint(.red)
    }
}
