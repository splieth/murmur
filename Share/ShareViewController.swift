import DictatorKit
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
        var job: UUID?
    }

    static let session = "com.splieth.dictator.share.upload"

    private(set) var items: [Item] = []
    private let queue = AppGroup.queue
    private var pipeline: Pipeline?

    func start(_ providers: [NSItemProvider]) {
        let pipeline = Pipeline(
            name: Self.session,
            configuration: Pipeline.backgroundConfiguration(
                identifier: Self.session, appGroup: AppGroup.identifier
            ),
            queue: queue,
            server: { Settings().server },
            store: { AppGroup.transcriptStore() }
        )
        pipeline.onEvent { [weak self] event in
            Task { @MainActor in self?.handle(event) }
        }
        self.pipeline = pipeline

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
            items = [Item(name: "Nothing to transcribe", phase: .failed("Dictator only takes audio and video files."))]
        }
    }

    private func queued(_ result: Result<Job, any Error>, for id: UUID) {
        guard let index = items.firstIndex(where: { $0.id == id }) else { return }
        switch result {
        case .success(let job):
            items[index].job = job.id
            items[index].name = job.title ?? items[index].name
            pipeline?.submit(job)
        case .failure(let error):
            items[index].phase = .failed(error.localizedDescription)
        }
    }

    private func handle(_ event: Pipeline.Event) {
        switch event {
        case .started:
            break
        case .saved(let job, let url):
            let text = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
            update(job, .done(text.trimmingCharacters(in: .whitespacesAndNewlines)))
        case .nothingHeard(let job):
            update(job, .nothingHeard)
        case .failed(let job, let failure):
            update(job, .failed(failure.message))
        }
    }

    private func update(_ job: Job, _ phase: Phase) {
        guard let index = items.firstIndex(where: { $0.job == job.id }) else { return }
        items[index].phase = phase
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

    var body: some View {
        NavigationStack {
            List(model.items) { item in
                VStack(alignment: .leading, spacing: 8) {
                    Text(item.name)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    switch item.phase {
                    case .transcribing:
                        HStack(spacing: 8) {
                            ProgressView()
                            Text("Transcribing")
                        }
                    case .done(let text):
                        Text(text)
                            .textSelection(.enabled)
                        Button("Copy", systemImage: "doc.on.doc") {
                            UIPasteboard.general.string = text
                        }
                        .buttonStyle(.bordered)
                    case .nothingHeard:
                        Text("There was no speech in this file.")
                    case .failed(let message):
                        Text(message).foregroundStyle(.red)
                    }
                }
                .padding(.vertical, 4)
            }
            .navigationTitle("Dictator")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: close)
                }
            }
            .safeAreaInset(edge: .bottom) {
                if model.items.contains(where: { if case .transcribing = $0.phase { true } else { false } }) {
                    Text("You can close this. The transcript still ends up in iCloud Drive.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .padding()
                }
            }
        }
    }
}
