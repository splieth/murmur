import SwiftUI

/// How loud the microphone was at one moment, from 0 to 1.
struct SoundLevel: Identifiable, Equatable, Sendable {
    /// How many bars the waveform shows and how often a new one arrives.
    static let count = 36
    static let interval = 0.08

    let id: Int
    let value: Float
}

/// The last few seconds of sound as bars that travel from right to left.
struct Waveform: View {
    let levels: [SoundLevel]

    var body: some View {
        HStack(spacing: 3) {
            ForEach(levels) { level in
                Capsule()
                    .fill(Color.record)
                    .frame(width: 3, height: max(3, CGFloat(level.value) * 44))
                    .transition(.opacity)
            }
        }
        .frame(height: 44)
        .mask {
            LinearGradient(
                stops: [.init(color: .clear, location: 0), .init(color: .black, location: 0.35)],
                startPoint: .leading, endPoint: .trailing
            )
        }
        .animation(.linear(duration: SoundLevel.interval), value: levels)
        .accessibilityHidden(true)
    }
}

extension [SoundLevel] {
    /// A full row of silent bars, so the row has its width from the start.
    static var silence: [SoundLevel] {
        (0..<SoundLevel.count).map { SoundLevel(id: $0 - SoundLevel.count, value: 0) }
    }

    /// Pushes the oldest bar out and a new one in.
    mutating func push(_ value: Float) {
        let next = (last?.id ?? -1) + 1
        if count >= SoundLevel.count { removeFirst() }
        append(SoundLevel(id: next, value: value))
    }
}
