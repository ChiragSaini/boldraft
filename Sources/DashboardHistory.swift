import AppKit
import SwiftUI

enum TranscriptVersion: String {
    case raw = "Raw"
    case polished = "Polished"
    case transcript = "Transcript"

    var copyLabel: String { "Copy \(rawValue.lowercased())" }
}

struct TranscriptCopyButton: View {
    let entry: DictationOutput
    let version: TranscriptVersion
    @State private var feedback: String?

    var body: some View {
        Button {
            let result = entry.copy(preferPolished: version == .polished)
            feedback = result == nil ? "Copy failed" : "Copied"
        } label: {
            Label(feedback ?? version.copyLabel, systemImage: feedback == "Copied" ? "checkmark" : "doc.on.doc")
        }
        .help(version.copyLabel)
        .accessibilityLabel(feedback.map { "\(version.rawValue). \($0)." } ?? version.copyLabel)
        .task(id: feedback) {
            guard feedback != nil else { return }
            do { try await Task.sleep(for: .seconds(2)) } catch { return }
            feedback = nil
        }
    }
}

struct DashboardHistory: View {
    @ObservedObject var flow: Flow
    let showOverview: () -> Void
    @State private var query = ""
    @State private var confirmClear = false

    private var filteredHistory: [DictationOutput] {
        let term = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !term.isEmpty else { return flow.history }
        return flow.history.filter {
            $0.raw.localizedStandardContains(term) || ($0.polished?.localizedStandardContains(term) ?? false)
        }
    }

    var body: some View {
        LazyVStack(alignment: .leading, spacing: 23) {
            if !flow.pendingRecordings.isEmpty {
                DashboardGroup(title: "Recordings to recover", subtitle: "Retry transcription or find the original audio in Finder.") {
                    VStack(alignment: .leading, spacing: 10) {
                        ForEach(flow.pendingRecordings, id: \.self) { url in
                            recoveryRow(url)
                        }
                    }
                    .modifier(DashboardSurface())
                }
            }

            if flow.history.isEmpty {
                ContentUnavailableView {
                    Label("No transcripts yet", systemImage: "text.bubble")
                } description: {
                    Text("Completed dictations will appear here.")
                } actions: {
                    Button("Go to Overview", action: showOverview)
                }
                .frame(maxWidth: .infinity)
                .padding(.vertical, 16)
            } else {
                historyControls
                let results = filteredHistory
                if results.isEmpty {
                    ContentUnavailableView("No matching transcripts", systemImage: "magnifyingglass",
                                           description: Text("Try a different word or phrase."))
                        .frame(maxWidth: .infinity)
                } else {
                    ForEach(results) { entry in
                        transcript(entry)
                    }
                }
            }

            if flow.status.hasPrefix("Could not clear History") ||
                (flow.phase != "ready" && flow.phase != "listening") {
                Text(flow.status)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .alert("Clear transcript history?", isPresented: $confirmClear) {
            Button("Clear history", role: .destructive) { flow.clearHistory() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This permanently removes saved raw and polished transcripts. Recoverable audio stays in its folder.")
        }
    }

    private var historyControls: some View {
        HStack(spacing: 12) {
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("Search transcripts", text: $query)
                    .textFieldStyle(.plain)
                    .accessibilityIdentifier("transcriptSearch")
                if !query.isEmpty {
                    Button { query = "" } label: { Image(systemName: "xmark.circle.fill") }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Clear search")
                }
            }
            .modifier(DashboardSurface(padding: 9))
            Button("Clear history…") { confirmClear = true }
        }
    }

    private func recoveryRow(_ url: URL) -> some View {
        HStack(spacing: 10) {
            Image(systemName: "waveform")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                Text(date, format: .dateTime.month(.abbreviated).day().year().hour().minute())
            } else {
                Text("Saved recording")
            }
            Spacer()
            Button("Retry transcription") { flow.retryRecording(url) }.disabled(flow.busy)
            Button("Show in Finder") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
        }
    }

    private func transcript(_ entry: DictationOutput) -> some View {
        VStack(alignment: .leading, spacing: 13) {
            transcriptVersion(entry.isLegacy ? .transcript : .raw, text: entry.raw, entry: entry)
            if let polished = entry.polished {
                Divider()
                transcriptVersion(.polished, text: polished, entry: entry)
            }
        }
        .modifier(DashboardSurface())
    }

    private func transcriptVersion(_ version: TranscriptVersion, text: String, entry: DictationOutput) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text(version.rawValue).font(.headline)
                Spacer()
                TranscriptCopyButton(entry: entry, version: version)
            }
            Text(text)
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
