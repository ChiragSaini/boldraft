import AppKit
import SwiftUI

struct DashboardSettings: View {
    @ObservedObject var flow: Flow
    @Environment(\.colorScheme) private var colorScheme
    @State private var previewPhase: IndicatorPhase = .listening
    let page: DashboardPage

    var body: some View {
        VStack(alignment: .leading, spacing: 23) {
            switch page {
            case .dictation:
                dictation
            case .shortcuts:
                shortcuts
            case .providers:
                providers
            case .appearance:
                appearance
            case .overview, .history:
                EmptyView()
            }
        }
    }

    private var dictation: some View {
        Group {
            DashboardGroup(title: "Recognition language") {
                Picker("Language", selection: $flow.locale) {
                    if #available(macOS 26.0, *) {
                        Text("Hinglish (Hindi + English)").tag(HinglishRecognition.language)
                    }
                    Text("English (India)").tag("en-IN")
                    Text("English (US)").tag("en-US")
                    Text("Hindi (India)").tag("hi-IN")
                }
                .modifier(DashboardSurface())
            }

            DashboardGroup(title: "Personal dictionary", subtitle: "Add names and technical terms, one per line.") {
                TextEditor(text: $flow.dictionary)
                    .font(.system(.body, design: .monospaced))
                    .scrollContentBackground(.hidden)
                    .frame(minHeight: 145)
                    .accessibilityLabel("Personal dictionary")
                    .modifier(DashboardSurface(padding: 10))
            }
            DictationPermissions(flow: flow)
        }
    }

    private var shortcuts: some View {
        Group {
            ShortcutSettings(flow: flow, slot: 0, enabled: $flow.shortcutEnabled)
            ShortcutSettings(flow: flow, slot: 1, enabled: $flow.secondShortcutEnabled)
            if flow.capturingShortcut {
                Text("Press a modifier and key, a function key, or a mouse button. Press Escape to cancel.")
                    .foregroundStyle(.secondary)
            } else if flow.status == "Shortcut already assigned to the other slot" {
                Text(flow.status)
                    .foregroundStyle(.secondary)
            }
            if !CGPreflightListenEventAccess() {
                HStack {
                    Text("If global shortcuts don’t register, check Input Monitoring in System Settings.")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Grant permissions") { flow.permissions() }
                }
                .modifier(DashboardSurface())
            }
        }
    }

    private struct Provider: Identifiable {
        let id: String
        let name: String
        let detail: String
        let icon: String

        static let options = [
            Self(id: "local", name: "Offline", detail: "Keep the raw transcript and skip AI polishing.", icon: "macbook"),
            Self(id: "claude", name: "Claude Code", detail: "Use an existing Claude Code login.", icon: "terminal"),
            Self(id: "codex", name: "Codex", detail: "Use an existing Codex login.", icon: "terminal"),
            Self(id: "api", name: "OpenAI API", detail: "Use your own API key. Usage is billed separately.", icon: "key")
        ]
    }

    private var providers: some View {
        Group {
            DashboardGroup(title: "Text polishing provider") {
                VStack(spacing: 0) {
                    ForEach(Provider.options) { provider in
                        if provider.id != Provider.options.first?.id { Divider().padding(.leading, 44) }
                        providerRow(provider)
                    }
                }
                .modifier(DashboardSurface(padding: 0))
            }
            if flow.provider == "claude" || flow.provider == "codex" {
                cliSettings(isClaude: flow.provider == "claude")
            }
            if flow.provider == "api" {
                apiSettings
            }
        }
    }

    private func providerRow(_ provider: Provider) -> some View {
        let selected = flow.provider == provider.id
        return Button {
            flow.provider = provider.id
            flow.testResult = ""
        } label: {
            HStack(spacing: 12) {
                Image(systemName: provider.icon)
                    .foregroundStyle(.secondary)
                    .frame(width: 21)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(provider.name).font(.body.weight(.medium))
                    Text(provider.detail).font(.subheadline).foregroundStyle(.secondary)
                }
                Spacer()
                Image(systemName: selected ? "checkmark.circle.fill" : "circle")
                    .foregroundStyle(selected ? DashboardTheme.accent(colorScheme) : .secondary)
                    .accessibilityHidden(true)
            }
            .padding(12)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func cliSettings(isClaude: Bool) -> some View {
        DashboardGroup(title: isClaude ? "Claude Code settings" : "Codex settings",
                       subtitle: "Sign in through Terminal first. Polishing sends the transcript and dictionary to the selected provider.") {
            VStack(alignment: .leading, spacing: 11) {
                LabeledContent("Executable") {
                    TextField("Auto-detect", text: isClaude ? $flow.claudePath : $flow.codexPath)
                        .accessibilityLabel("Executable path")
                        .frame(maxWidth: 260)
                }
                LabeledContent("Model") {
                    TextField(isClaude ? "Model name" : "CLI default", text: isClaude ? $flow.claudeModel : $flow.codexModel)
                        .accessibilityLabel("Model name")
                        .frame(maxWidth: 260)
                }
                HStack {
                    Spacer()
                    Button(flow.testing ? "Testing…" : "Test connection") { flow.testProvider() }.disabled(flow.testing)
                }
                if !flow.testResult.isEmpty {
                    Text(flow.testResult).textSelection(.enabled).foregroundStyle(.secondary)
                }
            }
            .modifier(DashboardSurface())
        }
    }

    private var apiSettings: some View {
        DashboardGroup(title: "OpenAI API settings", subtitle: "Polishing sends the transcript and dictionary to OpenAI.") {
            VStack(alignment: .leading, spacing: 11) {
                LabeledContent("API key") {
                    SecureField("API key", text: $flow.key)
                        .accessibilityLabel("OpenAI API key")
                        .frame(maxWidth: 260)
                }
                LabeledContent("Model") {
                    TextField("Model name", text: $flow.model)
                        .accessibilityLabel("Model name")
                        .frame(maxWidth: 260)
                }
                HStack {
                    if flow.status == "Settings saved" || flow.status == "Keychain save failed" {
                        Text(flow.status).foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Save API key to Keychain") { flow.saveKey() }
                }
            }
            .modifier(DashboardSurface())
        }
    }

    private var appearance: some View {
        Group {
            DashboardGroup(title: "Floating indicator") {
                VStack(spacing: 12) {
                    HStack {
                        Text("Show floating indicator").accessibilityHidden(true)
                        Spacer()
                        Toggle("Show floating indicator", isOn: $flow.showIndicator)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    .onChange(of: flow.showIndicator) { _, _ in flow.refreshIndicator() }
                    Divider()
                    HStack {
                        VStack(alignment: .leading, spacing: 3) {
                            Text("Show while idle")
                            Text("Keep a small marker on screen between dictations.")
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityHidden(true)
                        Spacer()
                        Toggle("Show while idle", isOn: $flow.showIdleIndicator)
                            .labelsHidden()
                            .toggleStyle(.switch)
                    }
                    .disabled(!flow.showIndicator)
                    .onChange(of: flow.showIdleIndicator) { _, _ in flow.refreshIndicator() }
                    Divider()
                    HStack {
                        Text("Screen edge").accessibilityHidden(true)
                        Spacer()
                        Picker("Screen edge", selection: $flow.indicatorSide) {
                            Text("Bottom center").tag("bottom")
                            Text("Middle left").tag("left")
                            Text("Middle right").tag("right")
                        }
                        .labelsHidden()
                    }
                    .onChange(of: flow.indicatorSide) { _, _ in flow.refreshIndicator() }
                }
                .modifier(DashboardSurface())
            }
            DashboardGroup(title: "Indicator style", subtitle: "The indicator stays on the display where you start dictating.") {
                Picker("Preview state", selection: $previewPhase) {
                    Text("Idle").tag(IndicatorPhase.ready)
                    Text("Listening").tag(IndicatorPhase.listening)
                    Text("Processing").tag(IndicatorPhase.transcribing)
                    Text("Result").tag(IndicatorPhase.done)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: 330)
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 12), GridItem(.flexible())], spacing: 12) {
                    ForEach(IndicatorStyle.allCases, id: \.self) { style in
                        indicatorTile(style)
                    }
                }
            }
        }
    }

    private func indicatorTile(_ style: IndicatorStyle) -> some View {
        let selected = flow.indicatorStyle == style
        return Button {
            flow.selectIndicatorStyle(style)
        } label: {
            VStack(spacing: 0) {
                Indicator(style: style, phase: previewPhase, level: 0.74, message: "Raw saved in History", animated: false)
                    .frame(maxWidth: .infinity)
                    .frame(height: 61)
                    .background(DashboardTheme.rail(colorScheme))
                    .accessibilityHidden(true)
                HStack {
                    Text(style.rawValue).font(.body.weight(.medium))
                    Spacer()
                    if selected {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(DashboardTheme.accent(colorScheme))
                            .accessibilityHidden(true)
                    }
                }
                .padding(10)
            }
            .background(DashboardTheme.surface)
            .clipShape(RoundedRectangle(cornerRadius: 11))
            .overlay {
                RoundedRectangle(cornerRadius: 11)
                    .strokeBorder(selected ? DashboardTheme.accent(colorScheme) : DashboardTheme.border, lineWidth: selected ? 2 : 1)
                    .allowsHitTesting(false)
            }
            .contentShape(RoundedRectangle(cornerRadius: 11))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct ShortcutSettings: View {
    @ObservedObject var flow: Flow
    let slot: Int
    @Binding var enabled: Bool

    private var primary: Bool { slot == 0 }
    private var title: String { primary ? "Push to talk" : "Hands-free" }
    private var name: String { primary ? flow.shortcutName : flow.secondShortcutName }
    private var capturing: Bool { flow.capturingShortcut && flow.captureSlot == slot }

    var body: some View {
        DashboardGroup(title: title) {
            VStack(alignment: .leading, spacing: 12) {
                Toggle("Enable \(title.lowercased()) shortcut", isOn: $enabled)
                    .onChange(of: enabled) { _, value in
                        if !value && capturing { flow.capturingShortcut = false }
                        flow.resetShortcutGesture()
                    }
                Divider()
                HStack {
                    ShortcutKey(name: name)
                    Spacer()
                    if capturing {
                        Button("Cancel") { flow.capturingShortcut = false }
                    }
                    Button(capturing ? "Press input…" : "Record shortcut") { flow.beginShortcutCapture(slot) }
                        .disabled(flow.capturingShortcut)
                    presets
                }
                .disabled(!enabled)
                if primary {
                    Picker("Activation", selection: $flow.shortcutMode) {
                        Text("Hold to talk").tag("hold")
                        Text("Double tap and hold").tag("doubleHold")
                        Text("Tap to start or stop").tag("tapToggle")
                    }
                    .onChange(of: flow.shortcutMode) { _, _ in flow.resetShortcutGesture() }
                    .disabled(!enabled)
                    if enabled && flow.shortcutMode == "doubleHold" {
                        Slider(value: $flow.doubleTapWindow, in: 0.2...0.7, step: 0.05) {
                            Text("Double-tap interval: \(Int(flow.doubleTapWindow * 1_000)) ms")
                        }
                        .accessibilityValue("\(Int(flow.doubleTapWindow * 1_000)) milliseconds")
                        .onChange(of: flow.doubleTapWindow) { _, _ in flow.resetShortcutGesture() }
                    }
                } else {
                    Text("Tap once to start. Tap again to stop.").foregroundStyle(.secondary)
                }
            }
            .modifier(DashboardSurface())
        }
    }

    private var presets: some View {
        Menu("Presets") {
            Button("Fn / Globe") { setKeyboard("Fn / Globe", code: 63) }
            Button("Right Option") { setKeyboard("Right Option", code: 61) }
            Button("Right Control") { setKeyboard("Right Control", code: 62) }
            Divider()
            ForEach(2...8, id: \.self) { code in
                Button(Flow.mouseName(code)) {
                    flow.setShortcut(kind: "mouse", code: code, name: Flow.mouseName(code), slot: slot)
                }
            }
        }
        .fixedSize()
    }

    private func setKeyboard(_ name: String, code: Int) {
        flow.setShortcut(kind: "keyboard", code: code, name: name, slot: slot)
    }
}
