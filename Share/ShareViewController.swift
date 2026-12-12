import MurmurKit
import SwiftUI
import UIKit
import UniformTypeIdentifiers

final class ShareViewController: UIViewController {
    private let model = ShareModel()

    override func viewDidLoad() {
        super.viewDidLoad()
        let root = ShareView(model: model) { [weak self] in
            self?.extensionContext?.completeRequest(returningItems: nil)
        }
        let host = UIHostingController(rootView: root)
        addChild(host)
        host.view.frame = view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        view.addSubview(host.view)
        host.didMove(toParent: self)

        let items = extensionContext?.inputItems as? [NSExtensionItem] ?? []
        model.start(items.flatMap { $0.attachments ?? [] })
    }
}

@MainActor
@Observable
final class ShareModel {
    enum Phase {
        case transcribing
        case done(String)
        case nothingHeard
        case failed(String)
    }

    struct Item: Identifiable {
        let id = UUID()
        var name: String
        var phase: Phase
        var job: Job?
        /// The transcript's file, once it is saved.
        var url: URL?
        var metadata = Metadata()
    }

    static let session = "\(AppGroup.base).share.upload"

    private(set) var items: [Item] = []
    /// Tags in use on other transcripts, for the suggestions.
    private(set) var knownTags: [String] = []
    private let queue = AppGroup.queue
    /// File access can block on iCloud, so it stays off the main thread.
    private let files = DispatchQueue(label: "murmur.share.files")

    /// iOS reuses the extension's process for the next share, and a
    /// background session may exist only once in a process.
    private static let pipeline = Pipeline(
        name: session,
        configuration: Pipeline.backgroundConfiguration(identifier: session, appGroup: AppGroup.identifier),
        queue: AppGroup.queue,
        server: { Settings().server },
        store: { AppGroup.transcriptStore() }
    )

    func start(_ providers: [NSItemProvider]) {
        Self.pipeline.onEvent { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        files.async { [weak self] in
            guard let store = AppGroup.transcriptStore() else { return }
            let tags = store.list().compactMap { try? store.read($0).metadata }.tagsByUse
            Task { @MainActor in self?.knownTags = tags }
        }

        for provider in providers {
            guard let type = Self.mediaType(of: provider) else { continue }
            let suggestedName = provider.suggestedName
            let item = Item(name: suggestedName ?? "Audio", phase: .transcribing)
            items.append(item)
            let queue = queue
            // The file only exists until this closure returns, so it is
            // copied into the queue right here.
            _ = provider.loadFileRepresentation(forTypeIdentifier: type) { url, error in
                let result = Result<Job, any Error> {
                    guard let url else { throw error ?? CocoaError(.fileNoSuchFile) }
                    let title = suggestedName ?? url.deletingPathExtension().lastPathComponent
                    return try queue.add(audio: url, source: .shared, title: title)
                }
                Task { @MainActor in self.queued(result, for: item.id) }
            }
        }
        if items.isEmpty {
            items = [Item(name: "Nothing to transcribe", phase: .failed("Murmur only takes audio and video files."))]
        }
    }

    private func queued(_ result: Result<Job, any Error>, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case .success(let job):
            items[index].job = job
            items[index].name = job.title ?? items[index].name
            if !items[index].metadata.isEmpty {
                try? queue.setMetadata(items[index].metadata, for: job)
            }
            Self.pipeline.submit(job)
        case .failure(let error):
            items[index].phase = .failed(error.localizedDescription)
        }
    }

    private func handle(_ event: Pipeline.Event) {
        switch event {
        case .started:
            break
        case .saved(let job, let url):
            guard let index = items.firstIndex(where: { $0.job?.id == job.id }) else { return }
            items[index].url = url
            let metadata = items[index].metadata
            let id = items[index].id
            files.async { [weak self] in
                guard let store = AppGroup.transcriptStore() else { return }
                let transcript = Transcript(url: url)
                // What was changed while the transcript was being saved is
                // not in the file yet.
                if !metadata.isEmpty { try? store.setMetadata(metadata, for: transcript) }
                let text = (try? store.text(of: transcript)) ?? ""
                Task { @MainActor in self?.finish(id, text) }
            }
        case .nothingHeard(let job):
            update(job, .nothingHeard)
        case .failed(let job, let failure):
            update(job, .failed(failure.message))
        }
    }

    private func update(_ job: Job, _ phase: Phase) {
        guard let index = items.firstIndex(where: { $0.job?.id == job.id }) else { return }
        items[index].phase = phase
    }

    private func finish(_ id: UUID, _ text: String) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        items[index].phase = .done(text)
    }

    /// Contact and tags go into the transcript's file if it exists, and
    /// onto the job that will become the transcript if it does not.
    func setMetadata(_ metadata: Metadata, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }), items[index].metadata != metadata else { return }
        items[index].metadata = metadata
        let item = items[index]
        let queue = queue
        files.async {
            if let url = item.url {
                try? AppGroup.transcriptStore()?.setMetadata(metadata, for: Transcript(url: url))
            } else if let job = item.job {
                try? queue.setMetadata(metadata, for: job)
            }
        }
    }

    private static func mediaType(of provider: NSItemProvider) -> String? {
        provider.registeredTypeIdentifiers.first { identifier in
            guard let type = UTType(identifier) else { return false }
            return type.conforms(to: .audio) || type.conforms(to: .movie)
        }
    }
}

struct ShareView: View {
    let model: ShareModel
    let close: () -> Void

    private var isBusy: Bool {
        model.items.contains { if case .transcribing = $0.phase { true } else { false } }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: 10) {
                    ForEach(model.items) { item in
                        ItemCard(item: item, model: model)
                    }
                }
                .padding(16)
            }
            .background(Color(.systemGroupedBackground))
            .navigationTitle("Murmur")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: close)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if isBusy {
                    Text("You can close this. The transcript still ends up in iCloud Drive.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
        }
        .tint(.primary)
    }
}

private struct ItemCard: View {
    let item: ShareModel.Item
    let model: ShareModel
    @State private var copied = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(item.name)
                .font(.footnote.weight(.medium))
                .foregroundStyle(.secondary)
            switch item.phase {
            case .transcribing:
                Label("Transcribing", systemImage: "waveform")
                    .symbolEffect(.variableColor.iterative, options: .repeating)
            case .done(let text):
                Text(text)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                Button {
                    UIPasteboard.general.string = text
                    copied = true
                } label: {
                    Label(copied ? "Copied" : "Copy", systemImage: copied ? "checkmark" : "doc.on.doc")
                        .contentTransition(.symbolEffect(.replace))
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(Color(.systemBackground))
                        .padding(.horizontal, 16)
                        .padding(.vertical, 9)
                        .background(.primary, in: .capsule)
                }
                .buttonStyle(.plain)
                .sensoryFeedback(.success, trigger: copied) { _, new in new }
            case .nothingHeard:
                Text("There was no speech in this file.")
                    .foregroundStyle(.secondary)
            case .failed(let message):
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .symbolRenderingMode(.multicolor)
            }
            if isLabelled {
                Divider()
                MetadataEditor(
                    metadata: Binding(
                        get: { item.metadata },
                        set: { model.setMetadata($0, for: item.id) }
                    ),
                    knownTags: model.knownTags
                )
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground), in: .rect(cornerRadius: 20, style: .continuous))
    }

    /// Nothing will be saved for a file without speech or one that failed
    /// before it was queued, so there is nothing to label.
    private var isLabelled: Bool {
        switch item.phase {
        case .transcribing, .done: true
        case .nothingHeard: false
        case .failed: item.job != nil
        }
    }
}
