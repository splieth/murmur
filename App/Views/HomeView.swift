import DictatorKit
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
                ForEach(Day.group(model.transcripts)) { day in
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
                        description: Text("Record something, or share an audio file to Dictator.")
                    )
                }
            }
            .navigationTitle("Dictator")
            .navigationDestination(for: Transcript.self) { transcript in
                TranscriptView(transcript: transcript)
            }
            .toolbar {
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
            TranscriptRow(transcript: transcript)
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
