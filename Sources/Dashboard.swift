import AppKit
import AVFoundation
import Speech
import SwiftUI

enum DashboardPage: String, Identifiable {
    case overview = "Overview"
    case history = "History"
    case dictation = "Dictation"
    case shortcuts = "Shortcuts"
    case providers = "AI providers"
    case appearance = "Appearance"

    var id: Self { self }

    var icon: String {
        switch self {
        case .overview: "waveform"
        case .history: "clock"
        case .dictation: "mic"
        case .shortcuts: "keyboard"
        case .providers: "text.badge.checkmark"
        case .appearance: "rectangle.on.rectangle"
        }
    }

    var subtitle: String {
        switch self {
        case .overview: "Start a dictation or pick up your latest draft."
        case .history: "Find a transcript or recover an interrupted recording."
        case .dictation: "Choose a speech language and teach BolDraft the words you use."
        case .shortcuts: "Set separate controls for push-to-talk and hands-free dictation."
        case .providers: "Choose whether to polish transcripts after dictation."
        case .appearance: "Choose how the indicator looks and where it appears."
        }
    }
}

enum DashboardTheme {
    static let pine = Color(red: 0.06, green: 0.14, blue: 0.12)
    static let mint = Color(red: 0.80, green: 0.94, blue: 0.81)
    static let green = Color(red: 0.13, green: 0.35, blue: 0.23)
    static let surface = Color(nsColor: .controlBackgroundColor)
    static let border = Color(nsColor: .separatorColor).opacity(0.39)

    static func ground(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.09, green: 0.12, blue: 0.11) : Color(red: 0.95, green: 0.96, blue: 0.93)
    }

    static func rail(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? Color(red: 0.07, green: 0.10, blue: 0.09) : Color(red: 0.91, green: 0.93, blue: 0.89)
    }

    static func accent(_ scheme: ColorScheme) -> Color {
        scheme == .dark ? mint : green
    }
}

struct Dashboard: View {
    @ObservedObject var flow: Flow
    @Environment(\.colorScheme) private var colorScheme
    @State private var selection: DashboardPage? = .overview

    private var page: DashboardPage { selection ?? .overview }

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            VStack(spacing: 0) {
                if page != .overview { pageHeader }
                ScrollView {
                    pageContent
                        .frame(maxWidth: 880)
                        .padding(.horizontal, 36)
                        .padding(.top, page == .overview ? 38 : 12)
                        .padding(.bottom, 36)
                        .frame(maxWidth: .infinity)
                }
                .id(page)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(DashboardTheme.ground(colorScheme))
        }
        .tint(DashboardTheme.accent(colorScheme))
        .frame(minWidth: 740, minHeight: 540)
        .onAppear { flow.refreshIndicator() }
        .onChange(of: page) { _, _ in flow.capturingShortcut = false }
        .onDisappear { flow.capturingShortcut = false }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 19) {
            HStack(spacing: 10) {
                Image(nsImage: NSApplication.shared.applicationIconImage)
                    .resizable()
                    .frame(width: 35, height: 35)
                    .accessibilityHidden(true)
                Text("BolDraft")
                    .font(.system(size: 23, weight: .medium, design: .serif))
                    .tracking(-0.7)
            }
            .padding(.top, 42)
            .padding(.horizontal, 18)

            List(selection: $selection) {
                sidebarRow(.overview)
                sidebarRow(.history)
                Section("Settings") {
                    sidebarRow(.dictation)
                    sidebarRow(.shortcuts)
                    sidebarRow(.providers)
                    sidebarRow(.appearance)
                }
            }
            .listStyle(.sidebar)
            .scrollContentBackground(.hidden)
            .accessibilityLabel("BolDraft navigation")

        }
        .frame(width: 180)
        .background(DashboardTheme.rail(colorScheme))
    }

    private func sidebarRow(_ page: DashboardPage) -> some View {
        Label {
            Text(page.rawValue)
        } icon: {
            Image(systemName: page.icon).foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
        .tag(page)
        .accessibilityIdentifier("dashboard.\(page)")
    }

    private var pageHeader: some View {
        HStack(alignment: .top) {
            VStack(alignment: .leading, spacing: 5) {
                Text(page.rawValue)
                    .font(.system(size: 41, weight: .regular, design: .serif))
                    .tracking(-1.2)
                    .accessibilityAddTraits(.isHeader)
                Text(page.subtitle)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .frame(maxWidth: 880, alignment: .leading)
        .padding(.horizontal, 36)
        .padding(.top, 35)
        .padding(.bottom, 16)
        .frame(maxWidth: .infinity)
    }

    @ViewBuilder private var pageContent: some View {
        switch page {
        case .overview:
            DashboardOverview(flow: flow) { selection = $0 }
        case .history:
            DashboardHistory(flow: flow) { selection = .overview }
        case .dictation, .shortcuts, .providers, .appearance:
            DashboardSettings(flow: flow, page: page)
        }
    }
}

struct DashboardGroup<Content: View>: View {
    let title: String
    var subtitle: String? = nil
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13) {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                    .font(.system(size: 20, weight: .medium, design: .serif))
                    .accessibilityAddTraits(.isHeader)
                if let subtitle {
                    Text(subtitle).foregroundStyle(.secondary)
                }
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct DashboardSurface: ViewModifier {
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(DashboardTheme.surface, in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12).strokeBorder(DashboardTheme.border)
                    .allowsHitTesting(false)
            }
    }
}

private struct DashboardOverview: View {
    @ObservedObject var flow: Flow
    let navigate: (DashboardPage) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            RecordingPanel(flow: flow)
            DashboardGroup(title: "Dictation shortcuts") {
                VStack(spacing: 0) {
                    shortcut("Push to talk", value: flow.shortcutEnabled ? flow.shortcutName : nil,
                             instruction: pushInstruction, icon: "keyboard")
                    Divider().padding(.leading, 42)
                    shortcut("Hands-free", value: flow.secondShortcutEnabled ? flow.secondShortcutName : nil,
                             instruction: "Tap to start or stop", icon: "mic")
                }
                .modifier(DashboardSurface(padding: 0))
            }
            if let entry = flow.history.first {
                DashboardGroup(title: "Latest transcript") {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(entry.raw)
                            .lineLimit(3)
                            .textSelection(.enabled)
                        HStack(spacing: 8) {
                            TranscriptCopyButton(entry: entry, version: entry.isLegacy ? .transcript : .raw)
                            if entry.polished != nil {
                                TranscriptCopyButton(entry: entry, version: .polished)
                            }
                            Spacer()
                            Button("Open History") { navigate(.history) }
                        }
                    }
                    .modifier(DashboardSurface())
                }
            }
            if !flow.pendingRecordings.isEmpty {
                HStack {
                    Label("Recordings to recover", systemImage: "waveform.badge.exclamationmark")
                    Spacer()
                    Button("Open History") { navigate(.history) }
                }
                .modifier(DashboardSurface())
            }
            DictationPermissions(flow: flow)
        }
    }

    private var pushInstruction: String {
        switch flow.shortcutMode {
        case "doubleHold": "Double-tap, then hold to record"
        case "tapToggle": "Tap to start or stop"
        default: "Hold to record, release to stop"
        }
    }

    private func shortcut(_ title: String, value: String?, instruction: String, icon: String) -> some View {
        Button {
            navigate(.shortcuts)
        } label: {
            HStack(spacing: 12) {
                Image(systemName: icon)
                    .foregroundStyle(.secondary)
                    .frame(width: 22)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title).font(.body.weight(.medium))
                    Text(value == nil ? "Disabled" : instruction)
                        .font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer(minLength: 8)
                if let value {
                    ShortcutKey(name: value)
                }
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
            .padding(.horizontal, 15)
            .padding(.vertical, 11)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help("Edit \(title.lowercased()) shortcut")
    }
}

struct ShortcutKey: View {
    let name: String

    var body: some View {
        Text(name)
            .font(.system(.subheadline, design: .monospaced, weight: .medium))
            .lineLimit(1)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(.secondary.opacity(0.10), in: RoundedRectangle(cornerRadius: 5))
    }
}

private struct RecordingPanel: View {
    @ObservedObject var flow: Flow

    private var listening: Bool { flow.phase == "listening" }

    private var title: String {
        switch flow.phase {
        case "listening": "Listening…"
        case "transcribing": "Transcribing…"
        case "polishing": "Polishing…"
        default: "Test dictation"
        }
    }

    private var message: String {
        switch flow.phase {
        case "listening": flow.activeName.isEmpty ? "Speak now, then press Stop recording." : "\(flow.listeningHint) to stop."
        case "polishing": flow.status
        case "transcribing": "Your Mac is converting the full recording to text."
        default: flow.status == "Ready" ? "Try your microphone and see the result in History." : flow.status
        }
    }

    var body: some View {
        HStack(alignment: .center, spacing: 21) {
            VStack(alignment: .leading, spacing: 12) {
                Label("On-device speech", systemImage: "waveform")
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(DashboardTheme.mint.opacity(0.83))
                Text(title)
                    .font(.system(size: 41, weight: .regular, design: .serif))
                    .tracking(-1.4)
                    .accessibilityAddTraits(.isHeader)
                Text(message)
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.78))
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    flow.toggle()
                } label: {
                    Label(listening ? "Stop recording" : "Start test dictation",
                          systemImage: listening ? "stop.fill" : "mic.fill")
                        .font(.system(size: 13, weight: .semibold))
                        .padding(.vertical, 10)
                        .padding(.horizontal, 14)
                }
                .buttonStyle(RecordingButtonStyle(listening: listening))
                .disabled(flow.busy && !listening)
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)

            ZStack {
                RadialGradient(colors: [DashboardTheme.green.opacity(0.52), .clear],
                               center: .center, startRadius: 5, endRadius: 154)
                SignalTrace(color: DashboardTheme.mint, level: listening ? flow.level : nil,
                            moving: listening, detailed: true)
                    .frame(height: 132)
            }
            .frame(minWidth: 109, idealWidth: 245, maxWidth: 325)
            .frame(height: 190)
            .accessibilityHidden(true)
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 27)
        .padding(.vertical, 17)
        .background {
            RoundedRectangle(cornerRadius: 22).fill(DashboardTheme.pine)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 22)
                .strokeBorder(.white.opacity(0.10))
                .allowsHitTesting(false)
        }
    }
}

private struct RecordingButtonStyle: ButtonStyle {
    let listening: Bool
    @Environment(\.isEnabled) private var enabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(DashboardTheme.pine)
            .background(listening ? Color(red: 1, green: 0.84, blue: 0.79) : DashboardTheme.mint,
                        in: Capsule())
            .opacity(enabled ? (configuration.isPressed ? 0.78 : 1) : 0.5)
    }
}

struct DictationPermissions: View {
    @ObservedObject var flow: Flow
    @State private var access = Access.current

    private struct Access: Equatable {
        let microphone: Bool
        let speech: Bool
        let accessibility: Bool

        static var current: Self {
            Self(microphone: AVCaptureDevice.authorizationStatus(for: .audio) == .authorized,
                 speech: SFSpeechRecognizer.authorizationStatus() == .authorized,
                 accessibility: AXIsProcessTrusted())
        }

        var complete: Bool { microphone && speech && accessibility }
    }

    var body: some View {
        Group {
            if !access.complete {
                DashboardGroup(title: "Permissions", subtitle: "Allow microphone, speech recognition, and automatic paste.") {
                    VStack(alignment: .leading, spacing: 10) {
                        permission("Microphone", granted: access.microphone)
                        permission("Speech Recognition", granted: access.speech)
                        permission("Accessibility", granted: access.accessibility)
                        Button("Grant permissions") { flow.permissions() }
                            .padding(.top, 4)
                    }
                    .modifier(DashboardSurface())
                }
            }
        }
        .task {
            while !Task.isCancelled {
                let current = Access.current
                if current != access { access = current }
                do { try await Task.sleep(for: .seconds(2)) } catch { return }
            }
        }
    }

    private func permission(_ label: String, granted: Bool) -> some View {
        HStack {
            Label(label, systemImage: granted ? "checkmark.circle" : "circle")
            Spacer()
            Text(granted ? "Allowed" : "Needs access")
                .foregroundStyle(.secondary)
        }
        .accessibilityElement(children: .combine)
    }
}
