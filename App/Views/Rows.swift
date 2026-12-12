import MurmurKit
import SwiftUI

struct TranscriptRow: View {
    let transcript: Transcript
    let metadata: Metadata
    @State private var preview: String?
    @State private var failed = false

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                if let date = transcript.date {
                    Text(date, format: .dateTime.hour().minute())
                } else {
                    Text(transcript.name)
                        .lineLimit(1)
                }
                if let contact = metadata.contact {
                    Label(contact, systemImage: "person.fill")
                        .lineLimit(1)
                }
                if transcript.date != nil, let title = transcript.title {
                    Label(title, systemImage: "square.and.arrow.down")
                        .lineLimit(1)
                }
            }
            .labelStyle(.compact)
            .font(.footnote.weight(.medium))
            .foregroundStyle(.secondary)

            if failed {
                Text("This transcript could not be read.")
                    .foregroundStyle(.secondary)
            } else {
                Text(preview ?? "Loading the first lines of this transcript, which takes a moment.")
                    .lineLimit(3)
                    .redacted(reason: preview == nil ? .placeholder : [])
            }

            if !metadata.tags.isEmpty {
                Text(metadata.tags.map { "#\($0)" }.joined(separator: "  "))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .task(id: transcript) {
            preview = await transcript.loadText()
            failed = preview == nil
        }
    }
}

struct JobRow: View {
    let job: Job
    let retry: () -> Void
    let delete: () -> Void

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            icon
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 4) {
                Text(status)
                    .font(.subheadline.weight(.semibold))
                Text(job.title ?? job.createdAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                if case .failed(let failure) = job.state {
                    Text(failure.message)
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .lineLimit(4)
                    HStack(spacing: 10) {
                        Button("Try again", action: retry)
                        Button("Delete", role: .destructive, action: delete)
                    }
                    .buttonStyle(.bordered)
                    .buttonBorderShape(.capsule)
                    .controlSize(.small)
                    .padding(.top, 6)
                }
            }
            Spacer(minLength: 0)
        }
    }

    private var status: LocalizedStringKey {
        switch job.state {
        case .waiting: "Waiting to send"
        case .uploading: "Transcribing"
        case .transcribed: "Waiting for iCloud Drive"
        case .failed: "Could not transcribe"
        }
    }

    @ViewBuilder
    private var icon: some View {
        switch job.state {
        case .waiting:
            Image(systemName: "clock")
                .foregroundStyle(.secondary)
        case .uploading:
            Image(systemName: "waveform")
                .symbolEffect(.variableColor.iterative, options: .repeating)
        case .transcribed:
            Image(systemName: "icloud.slash")
                .foregroundStyle(.secondary)
        case .failed:
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
        }
    }
}

extension View {
    /// Draws a list row as a card on the canvas.
    func card() -> some View {
        self
            .padding(16)
            .background(Color.card, in: .rect(cornerRadius: 20, style: .continuous))
            .listRowSeparator(.hidden)
            .listRowBackground(Color.clear)
            .listRowInsets(EdgeInsets(top: 5, leading: 16, bottom: 5, trailing: 16))
    }
}

extension Transcript {
    /// Nil when the file cannot be read, for example because iCloud has
    /// not downloaded it and the phone is offline.
    func loadText() async -> String? {
        await Files.run { try? AppGroup.transcriptStore()?.text(of: self) }
    }
}

/// An icon and a text that sit closer together than in a standard label.
private struct CompactLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 3) {
            configuration.icon.imageScale(.small)
            configuration.title
        }
    }
}

private extension LabelStyle where Self == CompactLabelStyle {
    static var compact: CompactLabelStyle { CompactLabelStyle() }
}
