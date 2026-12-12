import ContactsUI
import MurmurKit
import SwiftUI

/// Two rows that say who a transcript is from and how it is tagged. The
/// app and the share sheet both use it.
struct MetadataEditor: View {
    @Binding var metadata: Metadata
    /// Tags in use on other transcripts, the most used first.
    let knownTags: [String]
    var allowsContact = true

    @State private var picksContact = false
    @State private var draft = ""
    @FocusState private var isTyping: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if allowsContact {
                contactRow
            }
            tagsRow
        }
        .font(.subheadline)
        .sheet(isPresented: $picksContact) {
            ContactPicker { name in metadata.contact = name }
                .ignoresSafeArea()
        }
    }

    private var contactRow: some View {
        HStack(spacing: 10) {
            Image(systemName: "person.crop.circle")
                .foregroundStyle(.secondary)
                .frame(width: 22)
            Button {
                picksContact = true
            } label: {
                Text(metadata.contact ?? "Add a contact")
                    .foregroundStyle(metadata.contact == nil ? .secondary : .primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Opens your contacts")
            if metadata.contact != nil {
                Button("Remove contact", systemImage: "xmark.circle.fill") {
                    metadata.contact = nil
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.plain)
                .foregroundStyle(.tertiary)
            }
        }
    }

    private var tagsRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Image(systemName: "number")
                .foregroundStyle(.secondary)
                .frame(width: 22)
            VStack(alignment: .leading, spacing: 10) {
                FlowLayout(spacing: 6) {
                    ForEach(metadata.tags, id: \.self) { tag in
                        Button {
                            metadata.remove(tag: tag)
                        } label: {
                            HStack(spacing: 4) {
                                Text(tag)
                                Image(systemName: "xmark")
                                    .font(.caption2.weight(.bold))
                                    .foregroundStyle(.secondary)
                            }
                            .chip(filled: true)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove tag \(tag)")
                    }
                    TextField("Add a tag", text: $draft)
                        .focused($isTyping)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .submitLabel(.done)
                        .frame(width: 110)
                        .padding(.vertical, 5)
                        .onSubmit(commit)
                        .onChange(of: draft) {
                            if draft.contains(",") { commit() }
                        }
                }
                if isTyping, !suggestions.isEmpty {
                    FlowLayout(spacing: 6) {
                        ForEach(suggestions, id: \.self) { tag in
                            Button(tag) {
                                metadata.add(tag: tag, known: knownTags)
                                draft = ""
                            }
                            .buttonStyle(.plain)
                            .chip(filled: false)
                        }
                    }
                }
            }
        }
    }

    /// Known tags the transcript does not have yet, narrowed by what is
    /// being typed.
    private var suggestions: [String] {
        let typed = draft.trimmingCharacters(in: .whitespaces)
        return knownTags
            .filter { !metadata.has(tag: $0) }
            .filter { typed.isEmpty || $0.localizedCaseInsensitiveContains(typed) }
            .prefix(6)
            .map(\.self)
    }

    private func commit() {
        for tag in Metadata.tags(in: draft) {
            metadata.add(tag: tag, known: knownTags)
        }
        draft = ""
    }
}

private extension View {
    func chip(filled: Bool) -> some View {
        self
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background {
                if filled {
                    Capsule().fill(Color(.tertiarySystemFill))
                } else {
                    Capsule().strokeBorder(Color(.separator))
                }
            }
    }
}

/// The system's contact list. The app only ever sees the contact that was
/// picked, so it needs no permission.
private struct ContactPicker: UIViewControllerRepresentable {
    let onPick: (String) -> Void

    func makeUIViewController(context: Context) -> CNContactPickerViewController {
        let picker = CNContactPickerViewController()
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: CNContactPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator {
        Coordinator(onPick: onPick)
    }

    final class Coordinator: NSObject, CNContactPickerDelegate {
        let onPick: (String) -> Void

        init(onPick: @escaping (String) -> Void) {
            self.onPick = onPick
        }

        func contactPicker(_ picker: CNContactPickerViewController, didSelect contact: CNContact) {
            let name = CNContactFormatter.string(from: contact, style: .fullName) ?? contact.organizationName
            if !name.isEmpty { onPick(name) }
        }
    }
}

/// Lays its views out in rows and starts a new row when one is full.
struct FlowLayout: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        let frames = frames(for: subviews, width: width)
        return CGSize(
            width: proposal.width ?? (frames.map(\.maxX).max() ?? 0),
            height: frames.map(\.maxY).max() ?? 0
        )
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (subview, frame) in zip(subviews, frames(for: subviews, width: bounds.width)) {
            subview.place(
                at: CGPoint(x: bounds.minX + frame.minX, y: bounds.minY + frame.minY),
                proposal: ProposedViewSize(frame.size)
            )
        }
    }

    private func frames(for subviews: Subviews, width: CGFloat) -> [CGRect] {
        var frames: [CGRect] = []
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > 0, x + size.width > width {
                x = 0
                y += rowHeight + spacing
                rowHeight = 0
            }
            frames.append(CGRect(origin: CGPoint(x: x, y: y), size: size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
        return frames
    }
}
