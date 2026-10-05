import SwiftUI

/// The record button and, while a recording runs, its time.
struct RecordBar: View {
    let startedAt: Date?
    let action: () -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var isRecording: Bool { startedAt != nil }

    var body: some View {
        VStack(spacing: 18) {
            if let startedAt {
                VStack(spacing: 2) {
                    Text(startedAt, style: .timer)
                        .font(.system(size: 46, weight: .semibold, design: .rounded))
                        .monospacedDigit()
                        .multilineTextAlignment(.center)
                    HStack(spacing: 6) {
                        Circle()
                            .fill(Color.record)
                            .frame(width: 7, height: 7)
                        Text("Recording")
                    }
                    .font(.subheadline.weight(.medium))
                    .foregroundStyle(.secondary)
                }
                .transition(.opacity.combined(with: .scale(scale: 0.9, anchor: .bottom)))
            }

            Button(action: action) {
                ZStack {
                    if isRecording, !reduceMotion {
                        PulseRing()
                    }
                    Circle()
                        .fill(Color.record.gradient)
                        .shadow(color: Color.record.opacity(0.35), radius: 14, y: 6)
                    Image(systemName: isRecording ? "stop.fill" : "mic.fill")
                        .font(.system(size: 30, weight: .semibold))
                        .foregroundStyle(.white)
                        .contentTransition(.symbolEffect(.replace))
                }
                .frame(width: 80, height: 80)
            }
            .buttonStyle(PressStyle())
            .accessibilityLabel(isRecording ? "Stop and transcribe" : "Record")
            .sensoryFeedback(.impact, trigger: isRecording)
        }
        .frame(maxWidth: .infinity)
        .padding(.top, 40)
        .padding(.bottom, 10)
        .background {
            // The list fades out above the bar and never shows through it.
            VStack(spacing: 0) {
                LinearGradient(
                    colors: [Color.canvas.opacity(0), Color.canvas],
                    startPoint: .top, endPoint: .bottom
                )
                .frame(height: 32)
                Color.canvas
            }
            .ignoresSafeArea(edges: .bottom)
        }
        .animation(.snappy(duration: 0.35), value: isRecording)
    }
}

private struct PulseRing: View {
    var body: some View {
        Circle()
            .stroke(Color.record, lineWidth: 3)
            .phaseAnimator([false, true]) { ring, expanded in
                ring
                    .scaleEffect(expanded ? 1.55 : 1)
                    .opacity(expanded ? 0 : 0.6)
            } animation: { expanded in
                expanded ? .easeOut(duration: 1.5) : .linear(duration: 0.01)
            }
    }
}

private struct PressStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(configuration.isPressed ? 0.93 : 1)
            .animation(.snappy(duration: 0.2), value: configuration.isPressed)
    }
}

extension Color {
    /// Red is kept for recording. Everything else in the app is neutral.
    static let record = Color("AccentColor")
    static let canvas = Color(.systemGroupedBackground)
    static let card = Color(.secondarySystemGroupedBackground)
}
