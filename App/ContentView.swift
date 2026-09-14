import DictatorKit
import SwiftUI

struct ContentView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var showsSettings = false

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            List {
                if !model.jobs.isEmpty {
                    Section("In progress") {
                        ForEach(model.jobs) { job in
                            JobRow(job: job)
                        }
                    }
                }
                Section("Transcripts") {
                    if model.transcripts.isEmpty {
                        Text("Your transcripts will show up here and in the Dictator folder in iCloud Drive.")
                            .foregroundStyle(.secondary)
                    }
                    ForEach(model.transcripts) { transcript in
                        NavigationLink(value: transcript) {
                            TranscriptRow(transcript: transcript)
                        }
                    }
                    .onDelete { offsets in
                        offsets.map { model.transcripts[$0] }.forEach(model.delete)
                    }
                }
            }
            .navigationTitle("Dictator")
            .navigationDestination(for: Transcript.self) { transcript in
                TranscriptView(transcript: transcript)
            }
            .toolbar {
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
            .safeAreaInset(edge: .bottom) {
                RecordButton()
            }
            .refreshable { model.activate() }
            .sheet(isPresented: $showsSettings) {
                SettingsView()
            }
            .alert("Dictator", isPresented: .constant(model.notice != nil)) {
                Button("OK") { model.notice = nil }
            } message: {
                Text(model.notice ?? "")
            }
        }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                model.activate()
                showsSettings = showsSettings || Settings().server == nil
            }
        }
    }
}

private struct RecordButton: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(spacing: 8) {
            if let startedAt = model.recorder.startedAt {
                Text(startedAt, style: .timer)
                    .font(.title3.monospacedDigit())
            }
            Button(action: model.toggleRecording) {
                Image(systemName: model.recorder.isRecording ? "stop.fill" : "mic.fill")
                    .font(.system(size: 32))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(.red, in: .circle)
            }
            .accessibilityLabel(model.recorder.isRecording ? "Stop and transcribe" : "Record")
            .sensoryFeedback(.impact, trigger: model.recorder.isRecording)
        }
        .padding(.bottom, 12)
        .frame(maxWidth: .infinity)
    }
}

private struct JobRow: View {
    @Environment(AppModel.self) private var model
    let job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(job.title ?? job.createdAt.formatted(date: .abbreviated, time: .shortened))
            switch job.state {
            case .waiting:
                Text("Waiting").foregroundStyle(.secondary)
            case .uploading:
                Label("Transcribing", systemImage: "waveform").foregroundStyle(.secondary)
            case .transcribed:
                Text("Waiting for iCloud Drive").foregroundStyle(.secondary)
            case .failed(let failure):
                Text(failure.message).foregroundStyle(.red).lineLimit(4)
            }
        }
        .font(.subheadline)
        .swipeActions(edge: .trailing) {
            Button("Delete", systemImage: "trash", role: .destructive) { model.delete(job) }
            Button("Retry", systemImage: "arrow.clockwise") { model.retry(job) }
        }
    }
}

private struct TranscriptRow: View {
    let transcript: Transcript
    @State private var preview: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(preview ?? " ")
                .lineLimit(2)
            Text(transcript.name)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .task(id: transcript) {
            preview = await transcript.loadText()
        }
    }
}

private struct TranscriptView: View {
    let transcript: Transcript
    @State private var text: String?

    var body: some View {
        ScrollView {
            Text(text ?? "")
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
        }
        .navigationTitle(transcript.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if let text {
                Button("Copy", systemImage: "doc.on.doc") { UIPasteboard.general.string = text }
                ShareLink(item: text)
            }
        }
        .task {
            text = await transcript.loadText()
        }
    }
}

private extension Transcript {
    func loadText() async -> String? {
        await Task.detached {
            guard let store = AppGroup.transcriptStore() else { return nil }
            return try? store.text(of: self)
        }.value
    }
}
