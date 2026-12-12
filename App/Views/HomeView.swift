import MurmurKit
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.scenePhase) private var scenePhase
    @State private var path: [Transcript] = []
    @State private var showsSettings = false
    @State private var deleting: Transcript?

    var body: some View {
        NavigationStack(path: $path) {
            List {
                ForEach(model.jobs) { job in
                    JobRow(job: job, retry: { model.retry(job) }, delete: { model.delete(job) })
                        .card()
                        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                            Button("Delete", systemImage: "trash") { model.delete(job) }
                                .tint(.red)
                            Button("Try again", systemImage: "arrow.clockwise") { model.retry(job) }
                        }
                        .contextMenu {
                            Button("Try again", systemImage: "arrow.clockwise") { model.retry(job) }
                            Button("Delete", systemImage: "trash", role: .destructive) { model.delete(job) }
                        }
                }
                if let filter = model.filter {
                    FilterBar(filter: filter) { model.filter = nil }
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 8, leading: 16, bottom: 0, trailing: 16))
                }
                ForEach(Day.group(model.visibleTranscripts)) { day in
                    Text(day.title)
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .listRowSeparator(.hidden)
                        .listRowBackground(Color.clear)
                        .listRowInsets(EdgeInsets(top: 18, leading: 22, bottom: 2, trailing: 22))
                    ForEach(day.transcripts) { transcript in
                        row(for: transcript)
                    }
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .background(Color.canvas)
            .overlay {
                if model.isLoaded, model.jobs.isEmpty, model.transcripts.isEmpty {
                    ContentUnavailableView(
                        "No transcripts yet",
                        systemImage: "waveform",
                        description: Text("Record something, or share an audio file to Murmur.")
                    )
                }
            }
            .navigationTitle("Murmur")
            .navigationDestination(for: Transcript.self) { transcript in
                TranscriptView(transcript: transcript)
            }
            .toolbar {
                if !model.contacts.isEmpty || !model.knownTags.isEmpty {
                    FilterMenu()
                }
                Button("Settings", systemImage: "gearshape") { showsSettings = true }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                VStack(spacing: 0) {
                    if let notice = model.notice {
                        Toast(text: notice) { model.notice = nil }
                    }
                    LiveRecordBar()
                }
                .animation(.snappy, value: model.notice)
            }
            .refreshable { model.activate() }
            .sheet(isPresented: $showsSettings) {
                SettingsView()
            }
            .confirmationDialog(
                "Delete this transcript?",
                isPresented: .init(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                titleVisibility: .visible
            ) {
                Button("Delete", role: .destructive) {
                    if let deleting { model.delete(deleting) }
                }
            } message: {
                Text("The file is removed from iCloud Drive on all your devices.")
            }
        }
        .tint(.primary)
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                model.activate()
                showsSettings = showsSettings || Settings().server == nil
            }
        }
    }

    private func row(for transcript: Transcript) -> some View {
        Button {
            path.append(transcript)
        } label: {
            TranscriptRow(transcript: transcript, metadata: model.metadata(for: transcript))
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .card()
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            Button("Delete", systemImage: "trash") { deleting = transcript }
                .tint(.red)
        }
        .contextMenu {
            Button("Copy", systemImage: "doc.on.doc") {
                Task {
                    if let text = await transcript.loadText() {
                        UIPasteboard.general.string = text
                    } else {
                        model.notice = "This transcript could not be read."
                    }
                }
            }
            Button("Delete", systemImage: "trash", role: .destructive) { deleting = transcript }
        }
    }
}

/// One contact or one tag at a time.
private struct FilterMenu: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Menu("Filter", systemImage: model.filter == nil
            ? "line.3.horizontal.decrease" : "line.3.horizontal.decrease.circle.fill") {
            if model.filter != nil {
                Button("Show all", systemImage: "xmark") { model.filter = nil }
            }
            if !model.contacts.isEmpty {
                Section("Contacts") {
                    ForEach(model.contacts, id: \.self) { name in
                        choice(name, .contact(name))
                    }
                }
            }
            if !model.knownTags.isEmpty {
                Section("Tags") {
                    ForEach(model.knownTags, id: \.self) { tag in
                        choice("#\(tag)", .tag(tag))
                    }
                }
            }
        }
    }

    private func choice(_ title: String, _ filter: AppModel.Filter) -> some View {
        Button {
            model.filter = model.filter == filter ? nil : filter
        } label: {
            if model.filter == filter {
                Label(title, systemImage: "checkmark")
            } else {
                Text(title)
            }
        }
    }
}

/// Says what the list is filtered by and takes the filter away again.
private struct FilterBar: View {
    let filter: AppModel.Filter
    let clear: () -> Void

    var body: some View {
        Button(action: clear) {
            HStack(spacing: 6) {
                switch filter {
                case .contact(let name):
                    Image(systemName: "person.fill").imageScale(.small)
                    Text(name)
                case .tag(let tag):
                    Text("#\(tag)")
                }
                Image(systemName: "xmark")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.secondary)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, 12)
            .padding(.vertical, 7)
            .background(Color.card, in: .capsule)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Remove the filter")
    }
}

/// Reads the sound levels itself, so only the bar is redrawn when they
/// change several times a second.
private struct LiveRecordBar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        RecordBar(
            startedAt: model.recorder.startedAt,
            levels: model.recorder.levels,
            action: model.toggleRecording
        )
    }
}

/// The transcripts of one calendar day.
private struct Day: Identifiable {
    let id: Date
    let transcripts: [Transcript]

    var title: String {
        guard id != .distantPast else { return "Other" }
        let calendar = Calendar.current
        if calendar.isDateInToday(id) || calendar.isDateInYesterday(id) {
            return Self.relative.string(from: id)
        }
        let sameYear = calendar.isDate(id, equalTo: .now, toGranularity: .year)
        return id.formatted(sameYear
            ? .dateTime.weekday(.wide).day().month(.wide)
            : .dateTime.weekday(.wide).day().month(.wide).year())
    }

    /// Newest day first. Files without a date in their name end up in one
    /// group at the bottom.
    static func group(_ transcripts: [Transcript]) -> [Day] {
        let calendar = Calendar.current
        let byDay = Dictionary(grouping: transcripts) { transcript in
            transcript.date.map(calendar.startOfDay) ?? .distantPast
        }
        return byDay.keys.sorted(by: >).map { Day(id: $0, transcripts: byDay[$0] ?? []) }
    }

    /// Gives "Today" and "Yesterday" in the user's language.
    private static let relative: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()
}

private struct Toast: View {
    let text: String
    let dismiss: () -> Void

    var body: some View {
        Text(text)
            .font(.subheadline)
            .multilineTextAlignment(.center)
            .padding(.horizontal, 18)
            .padding(.vertical, 12)
            .background(.regularMaterial, in: .rect(cornerRadius: 18, style: .continuous))
            .padding(.horizontal, 24)
            .transition(.move(edge: .bottom).combined(with: .opacity))
            .onTapGesture(perform: dismiss)
            .task(id: text) {
                AccessibilityNotification.Announcement(text).post()
                // A newer notice cancels this task and must not be dismissed by it.
                guard (try? await Task.sleep(for: .seconds(5))) != nil else { return }
                dismiss()
            }
    }
}
