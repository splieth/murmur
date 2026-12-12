import MurmurKit
import SwiftUI

struct TranscriptView: View {
    @Environment(AppModel.self) private var model
    let transcript: Transcript
    @State private var text: String?
    @State private var failed = false
    @State private var copied = false

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                VStack(alignment: .leading, spacing: 4) {
                    if let title = transcript.title {
                        Text(title)
                            .font(.title3.weight(.semibold))
                    }
                    Text(transcript.date?.formatted(date: .complete, time: .shortened) ?? transcript.name)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
                if !failed {
                    MetadataEditor(
                        metadata: Binding(
                            get: { model.metadata(for: transcript) },
                            set: { model.setMetadata($0, for: transcript) }
                        ),
                        knownTags: model.knownTags
                    )
                    .padding(14)
                    .background(Color(.secondarySystemBackground), in: .rect(cornerRadius: 16, style: .continuous))
                }
                if failed {
                    Text("This transcript could not be read. It may not be downloaded from iCloud yet.")
                        .foregroundStyle(.secondary)
                } else {
                    Text(text ?? "")
                        .font(.body)
                        .lineSpacing(6)
                        .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.horizontal, 22)
            .padding(.vertical, 12)
        }
        .background(Color(.systemBackground))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let text {
                ShareLink(item: text)
            }
        }
        .safeAreaInset(edge: .bottom) {
            if let text {
                Button {
                    UIPasteboard.general.string = text
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .font(.body.weight(.semibold))
                        .foregroundStyle(Color(.systemBackground))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 15)
                        .background(.primary, in: .capsule)
                }
                .buttonStyle(.plain)
                .padding(.horizontal, 22)
                .padding(.bottom, 8)
                .sensoryFeedback(.success, trigger: copied) { _, new in new }
                .task(id: copied) {
                    guard copied else { return }
                    try? await Task.sleep(for: .seconds(2))
                    copied = false
                }
            }
        }
        .task {
            text = await transcript.loadText()
            failed = text == nil
        }
    }
}
