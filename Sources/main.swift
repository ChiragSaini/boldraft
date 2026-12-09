import SwiftUI
import AppKit
import AVFoundation
import Speech
import Carbon
import Security
import OSLog

@MainActor final class Flow: ObservableObject {
    @Published var status = "Ready"
    @Published var phase = "ready"
    @Published var level: Double = 0
    @Published var testResult = ""
    @Published var testing = false
    @AppStorage("showIndicator") var showIndicator = true
    @AppStorage("indicatorSide") var indicatorSide = "right"
    @Published private(set) var indicatorStyle = IndicatorStyle(rawValue: UserDefaults.standard.string(forKey: "indicatorStyle") ?? "") ?? .light
    @Published var transcript = ""
    @Published private(set) var history = DictationFiles.loadHistory()
    @Published private(set) var pendingRecordings: [URL] = []
    @Published private(set) var busy = false
    @AppStorage("locale") var locale = HinglishRecognition.defaultLanguage
    @AppStorage("provider") var provider = "local"
    @AppStorage("claudePath") var claudePath = ""
    @AppStorage("codexPath") var codexPath = ""
    @AppStorage("claudeModel") var claudeModel = "haiku"
    @AppStorage("codexModel") var codexModel = ""
    @AppStorage("model") var model = "gpt-4o-mini"
    @AppStorage("dictionary") var dictionary = ""
    @Published var key = ""
    private var recorder: AVAudioRecorder?
    private var meter: Task<Void, Never>?
    private var destination: TextInsertion.Destination?
    private var clipboardAtStart = 0
    private var recording = false
    private var generation = UUID()
    @AppStorage("shortcutEnabled") var shortcutEnabled = true
    @AppStorage("shortcutKind") var shortcutKind = "keyboard"
    @AppStorage("shortcutCode") var shortcutCode = 63
    @AppStorage("shortcutModifiers") var shortcutModifiers = 0
    @AppStorage("shortcutName") var shortcutName = "Fn / Globe"
    @AppStorage("shortcutMode") var shortcutMode = "hold"
    @AppStorage("doubleTapWindow") var doubleTapWindow = 0.35
    @Published var capturingShortcut = false
    @AppStorage("secondShortcutEnabled") var secondShortcutEnabled = true
    @AppStorage("secondShortcutKind") var secondShortcutKind = "mouse"
    @AppStorage("secondShortcutCode") var secondShortcutCode = 3
    @AppStorage("secondShortcutModifiers") var secondShortcutModifiers = 0
    @AppStorage("secondShortcutName") var secondShortcutName = "Mouse button 4"
    let secondShortcutMode = "tapToggle"
    @Published var captureSlot = 0
    @Published var activeMode = "hold"
    @Published var activeName = ""
    private var router = ShortcutRouter()
    private var monitor: Any?
    private var localMonitor: Any?
    private var overlay: NSPanel?
    init() {
        if shortcutMode == "doubleToggle" { shortcutMode = "tapToggle" }
        key = Self.readKey()
        refreshPendingRecordings()
        installHotkey()
        Logger(subsystem: "local.voiceflow.mac", category: "TextInsertion").notice(
            "Accessibility granted: \(AXIsProcessTrusted(), privacy: .public). Keyboard event posting granted: \(CGPreflightPostEventAccess(), privacy: .public)."
        )
    }
    func refreshIndicator() { if showIndicator { showOverlay() } else { overlay?.orderOut(nil) } }
    func selectIndicatorStyle(_ style: IndicatorStyle) {
        indicatorStyle = style
        UserDefaults.standard.set(style.rawValue, forKey: "indicatorStyle")
        refreshIndicator()
    }
    func testProvider() {
        guard !testing else { return }; testing=true; testResult="Testing…"
        let selected=provider; let path=selected == "claude" ? claudePath : codexPath; let model=selected == "claude" ? claudeModel : codexModel
        Task { defer { testing=false }; do { let result=try await CLIRefiner.clean("umm i will send the pull request tomorrow", dictionary:"", provider:selected, path:path, model:model); testResult="Success: " + result } catch { testResult="Test failed: " + error.localizedDescription + ". Check CLI login, model and executable path." } }
    }
    static let service = "local.voiceflow.openai"
    static func readKey() -> String {
        let query: [String: Any] = [kSecClass as String:kSecClassGenericPassword, kSecAttrService as String:service, kSecAttrAccount as String:"api", kSecReturnData as String:true]
        var result: CFTypeRef?; SecItemCopyMatching(query as CFDictionary, &result)
        return (result as? Data).flatMap { String(data:$0, encoding:.utf8) } ?? ""
    }
    func saveKey() {
        let q: [String:Any] = [kSecClass as String:kSecClassGenericPassword,kSecAttrService as String:Self.service,kSecAttrAccount as String:"api"]
        SecItemDelete(q as CFDictionary)
        if !key.isEmpty { var item=q; item[kSecValueData as String]=Data(key.utf8); if SecItemAdd(item as CFDictionary,nil) != errSecSuccess { status="Keychain save failed"; return } }
        status="Settings saved"
    }
    func permissions() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String:true] as CFDictionary
        if AXIsProcessTrustedWithOptions(options), !CGPreflightPostEventAccess() {
            _ = CGRequestPostEventAccess()
        }
        SFSpeechRecognizer.requestAuthorization { _ in }
        AVCaptureDevice.requestAccess(for:.audio) { _ in }
    }
    private static let shortcutFlags: NSEvent.ModifierFlags = [.command,.option,.control,.shift,.function]
    private func hint(_ name: String, _ mode: String) -> String {
        switch mode { case "doubleHold": return "Double tap + hold \(name)"; case "tapToggle": return "Tap \(name)"; default: return "Hold \(name)" }
    }
    var shortcutHints: [String] {
        var hints: [String] = []
        if shortcutEnabled { hints.append(hint(shortcutName, shortcutMode)) }
        if secondShortcutEnabled { hints.append(hint(secondShortcutName, secondShortcutMode)) }
        return hints.isEmpty ? ["Shortcuts disabled"] : hints
    }
    var shortcutHint: String { shortcutHints.joined(separator: " · ") }
    var listeningHint: String {
        guard !activeName.isEmpty else { return "Stop from menu bar" }
        return activeMode == "tapToggle" ? "Tap \(activeName)" : "Release \(activeName)"
    }
    func resetShortcutGesture() {
        if router.owner != nil && recording { stop() }; router.reset()
    }
    func beginShortcutCapture(_ slot: Int = 0) { resetShortcutGesture(); captureSlot = slot; capturingShortcut = true }
    func installHotkey() {
        let mask: NSEvent.EventTypeMask = [.flagsChanged,.keyDown,.keyUp,.otherMouseDown,.otherMouseUp]
        monitor = NSEvent.addGlobalMonitorForEvents(matching:mask) { [weak self] e in
            Task { @MainActor in self?.handleShortcut(e, local:false) }
        }
        localMonitor = NSEvent.addLocalMonitorForEvents(matching:mask) { [weak self] e in
            // Local capture consumes the binding event, but normal input is observed only.
            let consumeEvent = MainActor.assumeIsolated { () -> Bool in
                let capture = self?.capturingShortcut == true
                self?.handleShortcut(e, local:true)
                return capture
            }
            return consumeEvent ? nil : e
        }
    }
    private func modifierForKey(_ code: Int) -> NSEvent.ModifierFlags? {
        switch code { case 63: return .function; case 54,55: return .command; case 56,60: return .shift; case 58,61: return .option; case 59,62: return .control; default: return nil }
    }
    private func handleShortcut(_ e: NSEvent, local: Bool) {
        let mouse = e.type == .otherMouseDown || e.type == .otherMouseUp
        let code = mouse ? e.buttonNumber : Int(e.keyCode)
        let modifier = mouse ? nil : modifierForKey(code)
        let flags = e.modifierFlags.intersection(Self.shortcutFlags)
        let pressed: Bool
        if e.type == .flagsChanged { guard let modifier else { return }; pressed = flags.contains(modifier) }
        else { pressed = e.type == .keyDown || e.type == .otherMouseDown }
        if e.type == .keyDown && e.isARepeat { return }
        if capturingShortcut {
            guard local, pressed else { return }
            if !mouse && code == 53 { capturingShortcut = false; return }
            // Modifier keys alone can be bound using the preset picker. Capture combos on keyDown.
            if e.type == .flagsChanged { if code == 63 { setShortcut(kind:"keyboard",code:63,name:"Fn / Globe") }; return }
            if mouse { setShortcut(kind:"mouse",code:code,name:Self.mouseName(code)); return }
            // Avoid bare printable keys triggering while typing.
            let chord = flags.intersection([.command,.option,.control,.shift,.function])
            guard !chord.isEmpty || [96,97,98,99,100,101,103,105,106,107,109,111,113,118,120,122].contains(code) else { status="Use a modifier + key, or a function key"; return }
            var name = ""
            for (flag,symbol) in [(NSEvent.ModifierFlags.control,"⌃"),(.option,"⌥"),(.shift,"⇧"),(.command,"⌘"),(.function,"Fn+")] { if chord.contains(flag) { name += symbol } }
            let key = e.charactersIgnoringModifiers?.uppercased() ?? ""
            name += key.unicodeScalars.allSatisfy { $0.value < 0xF700 && $0.value >= 32 } && !key.isEmpty ? key : "Key \(code)"
            setShortcut(kind:"keyboard",code:code,name:name,modifiers:Int(chord.rawValue)); return
        }
        let kind = mouse ? "mouse" : "keyboard"
        let bindings = [ShortcutBinding(enabled:shortcutEnabled,kind:shortcutKind,code:shortcutCode,modifiers:shortcutModifiers,mode:shortcutMode), ShortcutBinding(enabled:secondShortcutEnabled,kind:secondShortcutKind,code:secondShortcutCode,modifiers:secondShortcutModifiers,mode:secondShortcutMode)]
        let mods = mouse || e.type == .flagsChanged ? 0 : Int(flags.rawValue)
        guard let decision = router.event(bindings:bindings,kind:kind,code:code,modifiers:mods,pressed:pressed,time:e.timestamp,interval:doubleTapWindow,recording:recording,busy:busy) else { return }
        switch decision.action {
        case .start:
            activeMode = bindings[decision.slot].mode; activeName = decision.slot == 0 ? shortcutName : secondShortcutName
            start(); if !recording { router.reset(); activeName = "" }
        case .stop: stop()
        case .toggle: break
        }
    }
    static func mouseName(_ code: Int) -> String { switch code { case 2: return "Middle mouse"; case 3: return "Mouse button 4"; case 4: return "Mouse button 5"; default: return "Mouse button \(code+1)" } }
    func setShortcut(kind:String,code:Int,name:String,modifiers:Int=0,slot:Int?=nil) {
        let selected = slot ?? captureSlot
        let conflict = selected == 0 ? (secondShortcutEnabled && secondShortcutKind == kind && secondShortcutCode == code && secondShortcutModifiers == modifiers) : (shortcutEnabled && shortcutKind == kind && shortcutCode == code && shortcutModifiers == modifiers)
        guard !conflict else { status="Shortcut already assigned to the other slot"; capturingShortcut=false; return }
        resetShortcutGesture()
        if selected == 0 { shortcutKind=kind; shortcutCode=code; shortcutName=name; shortcutModifiers=modifiers }
        else { secondShortcutKind=kind; secondShortcutCode=code; secondShortcutName=name; secondShortcutModifiers=modifiers }
        capturingShortcut=false
    }
    func toggle() { if recording { stop() } else if !busy { router.reset(); activeName=""; activeMode="hold"; start() } }
    func start() {
        guard !busy else { return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            status = "Grant microphone access, then retry"
            permissions()
            return
        }
        clipboardAtStart = NSPasteboard.general.changeCount
        do {
            let url = try DictationFiles.newRecording(locale: locale)
            let audio = try AVAudioRecorder(url: url, settings: [
                AVFormatIDKey: kAudioFormatLinearPCM,
                AVSampleRateKey: 16_000,
                AVNumberOfChannelsKey: 1,
                AVLinearPCMBitDepthKey: 16
            ])
            audio.isMeteringEnabled = true
            guard audio.record() else {
                try? FileManager.default.removeItem(at: url)
                status = "Could not start the microphone"
                return
            }
            recorder = audio
        } catch {
            status = "Could not start recording. \(error.localizedDescription)"
            return
        }
        destination = TextInsertion.destination()
        generation = UUID()
        transcript = ""
        recording = true
        busy = true
        status = "Listening…"
        phase = "listening"
        refreshIndicator()
        meter = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, let recorder = self.recorder else { return }
                guard recorder.isRecording else {
                    self.stopForRecovery()
                    return
                }
                recorder.updateMeters()
                let decibels = recorder.averagePower(forChannel: 0)
                self.level = min(1, pow(10, Double(decibels) / 20) * 9)
                try? await Task.sleep(for: .milliseconds(70))
            }
        }
    }

    private func closeRecording() -> URL? {
        guard let recorder else { return nil }
        recorder.stop()
        self.recorder = nil
        meter?.cancel()
        meter = nil
        recording = false
        router.clearOwner()
        level = 0
        return recorder.url
    }

    func stopForRecovery() {
        guard closeRecording() != nil else { return }
        destination = nil
        busy = false
        refreshPendingRecordings()
        showCompletion("Recording interrupted. Audio available in History", generation: generation)
    }

    func stop() {
        guard let url = closeRecording() else { return }
        let target = destination
        destination = nil
        transcribe(url, destination: target, clipboardVersion: clipboardAtStart, deliver: true)
    }

    func retryRecording(_ url: URL) {
        guard !busy, pendingRecordings.contains(url) else { return }
        generation = UUID()
        transcribe(url, destination: nil, clipboardVersion: NSPasteboard.general.changeCount, deliver: false)
    }

    private func transcribe(_ url: URL, destination: TextInsertion.Destination?, clipboardVersion: Int, deliver: Bool) {
        busy = true
        status = "Transcribing full recording…"
        phase = "transcribing"
        refreshIndicator()
        let language = DictationFiles.recordingLocale(url) ?? locale
        Task { [dictionary, generation] in
            do {
                let recognition = try await RecordingTranscriber.transcribe(url, language: language, dictionary: dictionary)
                let entry = DictationOutput(raw: recognition.text, recordingName: url.lastPathComponent)
                try replaceHistory([entry] + history)
                try? FileManager.default.removeItem(at: url)
                refreshPendingRecordings()
                finish(entry, alternatives: recognition.alternatives, destination: destination, clipboardVersion: clipboardVersion, deliver: deliver)
            } catch {
                busy = false
                refreshPendingRecordings()
                showCompletion("\(error.localizedDescription). Audio available in History", generation: generation)
            }
        }
    }

    private func finish(_ entry: DictationOutput, alternatives: [Recognition.Alternative], destination: TextInsertion.Destination?, clipboardVersion: Int, deliver: Bool) {
        let raw = entry.raw
        transcript = raw
        let clipboardChanged = NSPasteboard.general.changeCount != clipboardVersion
        let rawClipboardVersion = deliver && !clipboardChanged ? entry.copy() : nil
        let insertion = rawClipboardVersion.map { _ in TextInsertion.insert(raw, into: destination) }
        let rawStatus: String
        switch insertion {
        case .inserted: rawStatus = "Raw inserted"
        case .pasteRequested: rawStatus = "Raw paste sent"
        case .permissionRequired: rawStatus = "Allow Accessibility to paste raw text"
        case .focusChanged: rawStatus = "Original field changed. Raw copied"
        case .noInput: rawStatus = "Raw copied. Focus a text field"
        case .unconfirmed: rawStatus = "Raw copied. Paste unconfirmed"
        case nil: rawStatus = deliver && clipboardChanged ? "Clipboard changed. Raw saved in History" : "Raw saved in History"
        }
        // Give an app receiving Command-V time to read the raw pasteboard item.
        let pasteReady = ContinuousClock.now + .milliseconds(insertion == .pasteRequested ? 400 : 0)
        busy = false

        let completedGeneration = generation
        let selectedProvider = provider
        guard selectedProvider != "local" else {
            showCompletion(rawStatus, generation: completedGeneration)
            return
        }

        status = rawStatus
        phase = "polishing"
        refreshIndicator()
        let cliPath = selectedProvider == "claude" ? claudePath : codexPath
        let selectedModel = selectedProvider == "api" ? model : (selectedProvider == "claude" ? claudeModel : codexModel)
        Task { [dictionary, key] in
            do {
                let polished: String
                if selectedProvider == "api" {
                    guard !key.isEmpty else { throw URLError(.userAuthenticationRequired) }
                    polished = try await refine(raw, key: key, model: selectedModel, dictionary: dictionary, alternatives: alternatives)
                } else {
                    polished = try await CLIRefiner.clean(raw, dictionary: dictionary, provider: selectedProvider, path: cliPath, model: selectedModel, alternatives: alternatives)
                }
                try await ContinuousClock().sleep(until: pasteReady)
                guard let index = history.firstIndex(where: { $0.id == entry.id }) else { return }
                var updatedHistory = history
                updatedHistory[index].polished = polished
                try replaceHistory(updatedHistory)
                // Keep later copies intact, including a newer dictation or a manual copy.
                let polishedCopied = rawClipboardVersion == NSPasteboard.general.changeCount
                    && history[index].copy(preferPolished: true) != nil
                let polishedStatus = polishedCopied ? "Polished copied" : "Polished in History"
                showCompletion("\(rawStatus). \(polishedStatus)", generation: completedGeneration)
            } catch {
                guard history.contains(where: { $0.id == entry.id }) else { return }
                showCompletion("\(rawStatus). AI polishing failed", generation: completedGeneration)
            }
        }
    }

    private func showCompletion(_ message: String, generation completedGeneration: UUID) {
        guard generation == completedGeneration else { return }
        status = message
        phase = "done"
        refreshIndicator()
        Task {
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            guard generation == completedGeneration else { return }
            phase = "ready"
            refreshIndicator()
        }
    }

    private func refine(_ text: String, key: String, model: String, dictionary: String, alternatives: [Recognition.Alternative]) async throws -> String {
        var r=URLRequest(url:URL(string:"https://api.openai.com/v1/chat/completions")!); r.httpMethod="POST"; r.timeoutInterval=60; r.setValue("Bearer \(key)",forHTTPHeaderField:"Authorization"); r.setValue("application/json",forHTTPHeaderField:"Content-Type")
        let input = try PolishingPrompt.input(transcript: text, dictionary: dictionary, alternatives: alternatives)
        r.httpBody=try JSONSerialization.data(withJSONObject:["model":model,"messages":[["role":"system","content":PolishingPrompt.instructions],["role":"user","content":input]]])
        let (data,response)=try await URLSession.shared.data(for:r); guard let http=response as? HTTPURLResponse, (200..<300).contains(http.statusCode), let json=try JSONSerialization.jsonObject(with:data) as? [String:Any], let choices=json["choices"] as? [[String:Any]], let msg=choices.first?["message"] as? [String:Any], let value=msg["content"] as? String, !value.trimmingCharacters(in:.whitespacesAndNewlines).isEmpty else { throw URLError(.cannotParseResponse) }; return value.trimmingCharacters(in:.whitespacesAndNewlines)
    }
    private func replaceHistory(_ updated: [DictationOutput]) throws {
        try DictationFiles.saveHistory(updated)
        history = updated
    }

    private func refreshPendingRecordings() {
        let completed = Set(history.compactMap(\.recordingName))
        pendingRecordings = DictationFiles.pendingRecordings().filter { !completed.contains($0.lastPathComponent) }
    }

    func clearHistory() {
        do {
            try replaceHistory([])
            UserDefaults.standard.removeObject(forKey: "dictationHistory")
            UserDefaults.standard.removeObject(forKey: "history")
            if phase == "polishing" { showCompletion("History cleared", generation: generation) }
        } catch {
            status = "Could not clear History. \(error.localizedDescription)"
        }
    }
    private func showOverlay() {
        let size = indicatorStyle.size
        if overlay == nil {
            let panel = NSPanel(contentRect: CGRect(origin: .zero, size: size), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
            panel.isOpaque = false
            panel.backgroundColor = .clear
            panel.level = .floating
            panel.ignoresMouseEvents = true
            panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
            panel.contentView = NSHostingView(rootView: Indicator(flow: self))
            overlay = panel
        }
        guard let overlay else { return }
        let screen = NSScreen.screens.first { $0.frame.contains(NSEvent.mouseLocation) } ?? NSScreen.main
        let origin: CGPoint
        if let frame = screen?.visibleFrame {
            origin = CGPoint(x: indicatorSide == "right" ? frame.maxX - size.width - 10 : frame.minX + 10,
                             y: frame.midY - size.height / 2)
        } else {
            origin = overlay.frame.origin
        }
        overlay.setFrame(CGRect(origin: origin, size: size), display: true)
        overlay.orderFrontRegardless()
    }
}
struct Dashboard: View {
    @ObservedObject var flow:Flow
    @State private var page = "Overview"
    let pages = ["Overview","AI providers","Dictation","Shortcuts","Appearance","History"]
    @ViewBuilder func shortcutEditor(slot:Int,title:String,enabled:Binding<Bool>,name:String) -> some View {
        Toggle(title,isOn:enabled).onChange(of:enabled.wrappedValue) { _,_ in flow.resetShortcutGesture() }
        HStack {
            Text(name).font(.headline)
            Button(flow.capturingShortcut && flow.captureSlot == slot ? "Press input…" : "Record shortcut") { flow.beginShortcutCapture(slot) }.disabled(flow.capturingShortcut)
            if flow.capturingShortcut && flow.captureSlot == slot { Button("Cancel") { flow.capturingShortcut=false } }
            Menu("Presets") {
                Button("Fn / Globe") { flow.setShortcut(kind:"keyboard",code:63,name:"Fn / Globe",slot:slot) }
                Button("Right Option") { flow.setShortcut(kind:"keyboard",code:61,name:"Right Option",slot:slot) }
                Button("Right Control") { flow.setShortcut(kind:"keyboard",code:62,name:"Right Control",slot:slot) }
                ForEach(2...8,id:\.self) { code in Button(Flow.mouseName(code)) { flow.setShortcut(kind:"mouse",code:code,name:Flow.mouseName(code),slot:slot) } }
            }
        }.disabled(!enabled.wrappedValue)
        if slot == 0 {
            Picker("Activation", selection: $flow.shortcutMode) {
                Text("Hold to talk").tag("hold")
                Text("Double tap and hold").tag("doubleHold")
                Text("Tap to start or stop").tag("tapToggle")
            }.onChange(of: flow.shortcutMode) { _,_ in flow.resetShortcutGesture() }.disabled(!enabled.wrappedValue)
            if enabled.wrappedValue && flow.shortcutMode == "doubleHold" {
                Text("Double-tap interval: \(Int(flow.doubleTapWindow * 1000)) ms")
                Slider(value: $flow.doubleTapWindow, in: 0.2...0.7, step: 0.05)
                    .onChange(of: flow.doubleTapWindow) { _,_ in flow.resetShortcutGesture() }
            }
        } else {
            Text("Tap once to start. Tap again to stop.").foregroundStyle(.secondary)
        }
    }

    private var indicatorStyles: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 206), spacing: 12)], spacing: 12) {
            ForEach(IndicatorStyle.allCases, id: \.self) { style in
                let selected = flow.indicatorStyle == style
                Button {
                    flow.selectIndicatorStyle(style)
                } label: {
                    VStack(alignment: .leading, spacing: 8) {
                        Label(style.rawValue, systemImage: selected ? "largecircle.fill.circle" : "circle")
                            .font(.subheadline.weight(.medium))
                        Indicator(flow: flow, previewStyle: style)
                            .frame(height: 56).frame(maxWidth: .infinity).accessibilityHidden(true)
                    }
                    .padding(8).contentShape(Rectangle())
                    .background(Color.secondary.opacity(0.07), in: RoundedRectangle(cornerRadius: 10))
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
            }
        }
    }

    private func historyVersion(_ title: String, text: String, copy: @escaping () -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                Button("Copy \(title.lowercased())", action: copy)
            }
            Text(text).textSelection(.enabled)
        }
    }

    let icons = ["house","cpu","mic","keyboard","rectangle.on.rectangle","clock"]
    var body:some View {
        HStack(spacing:0) {
            VStack(alignment:.leading,spacing:8) {
                HStack { Image(systemName:"waveform.circle.fill").font(.system(size:30)).foregroundStyle(.mint); Text("BolDraft").font(.title2.bold()) }.padding(.bottom,22)
                ForEach(Array(pages.enumerated()),id:\.offset) { i,item in Button { page=item } label: { HStack { Image(systemName:icons[i]).frame(width:22); Text(item); Spacer() }.padding(10).background(page == item ? Color.accentColor.opacity(0.14) : Color.clear,in:RoundedRectangle(cornerRadius:8)) }.buttonStyle(.plain) }
                Spacer(); Text("●  \(flow.phase == "ready" ? "Ready" : flow.status)").font(.caption).foregroundStyle(.secondary); Text("Version 0.5").font(.caption2).foregroundStyle(.secondary)
            }.padding(20).frame(width:210).background(.regularMaterial)
            Divider()
            ScrollView { VStack(alignment:.leading,spacing:20) {
                Text(page).font(.largeTitle.bold())
                switch page {
                case "AI providers":
                    Text("Use an existing CLI login. No API key required for Claude or Codex.").foregroundStyle(.secondary)
                    ForEach([("claude","Claude Code","Haiku · subscription login"),("codex","Codex","ChatGPT subscription login"),("local","Offline","No cloud cleanup"),("api","OpenAI API","Optional · separately billed")],id:\.0) { item in
                        Button { flow.provider=item.0; flow.testResult="" } label: { HStack { Image(systemName:flow.provider == item.0 ? "largecircle.fill.circle" : "circle").foregroundStyle(flow.provider == item.0 ? Color.accentColor : Color.secondary); VStack(alignment:.leading) { Text(item.1).font(.headline); Text(item.2).font(.caption).foregroundStyle(.secondary) }; Spacer() }.padding(12).background(Color.secondary.opacity(0.07),in:RoundedRectangle(cornerRadius:10)) }.buttonStyle(.plain)
                    }
                    if flow.provider == "claude" { TextField("Claude executable (blank = auto)",text:$flow.claudePath); TextField("Claude model",text:$flow.claudeModel) }
                    if flow.provider == "codex" { TextField("Codex executable (blank = auto)",text:$flow.codexPath); TextField("Codex model (blank = CLI default)",text:$flow.codexModel) }
                    if flow.provider == "claude" || flow.provider == "codex" { Button(flow.testing ? "Testing…" : "Test connection") { flow.testProvider() }.disabled(flow.testing); Text(flow.testResult).font(.caption); Text("Authenticate in Terminal first. Transcript and dictionary are sent to the selected provider. Usage limits apply.").font(.caption).foregroundStyle(.secondary) }
                    if flow.provider == "api" { SecureField("OpenAI API key",text:$flow.key); TextField("Model",text:$flow.model); Button("Save API key to Keychain") { flow.saveKey() } }
                case "Dictation":
                    Picker("Recognition language", selection: $flow.locale) {
                        if #available(macOS 26.0, *) { Text("Hinglish (Hindi + English)").tag(HinglishRecognition.language) }
                        Text("English (India)").tag("en-IN")
                        Text("English (US)").tag("en-US")
                        Text("Hindi (India)").tag("hi-IN")
                    }
                    Text("Personal dictionary").font(.headline); Text("One term per line").foregroundStyle(.secondary); TextEditor(text:$flow.dictionary).frame(height:160).border(.quaternary)
                    Button("Grant permissions") { flow.permissions() }
                case "Shortcuts":
                    shortcutEditor(slot:0, title:"Shortcut 1 — Push to talk", enabled:$flow.shortcutEnabled, name:flow.shortcutName)
                    Divider()
                    shortcutEditor(slot:1, title:"Shortcut 2 — Hands-free", enabled:$flow.secondShortcutEnabled, name:flow.secondShortcutName)
                    Divider()
                    Text("Assign a different input to each shortcut. Use the same shortcut or the menu bar to stop a recording.").font(.caption).foregroundStyle(.secondary)
                    Text(flow.status).font(.caption)
                    Button("Grant permissions") { flow.permissions() }
                case "Appearance":
                    Toggle("Show floating status indicator",isOn:$flow.showIndicator).onChange(of:flow.showIndicator) { _,_ in flow.refreshIndicator() }
                    Picker("Screen edge",selection:$flow.indicatorSide) { Text("Middle right").tag("right"); Text("Middle left").tag("left") }.onChange(of:flow.indicatorSide) { _,_ in flow.refreshIndicator() }
                    Text("The indicator remains visible when the dashboard is closed. It follows the display under your pointer when dictation starts.").foregroundStyle(.secondary)
                    Text("Indicator style").font(.headline)
                    indicatorStyles
                case "History":
                    Button("Clear history") { flow.clearHistory() }.disabled(flow.history.isEmpty)
                    if !flow.pendingRecordings.isEmpty {
                        Text("Recordings to recover").font(.headline)
                        ForEach(flow.pendingRecordings, id: \.self) { url in
                            HStack {
                                if let date = try? url.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate {
                                    Text(date.formatted(date: .abbreviated, time: .shortened))
                                } else {
                                    Text("Saved recording")
                                }
                                Spacer()
                                Button("Retry transcription") { flow.retryRecording(url) }.disabled(flow.busy)
                                Button("Show Recording") { NSWorkspace.shared.activateFileViewerSelecting([url]) }
                            }
                        }
                        Divider()
                    }
                    ForEach(flow.history) { entry in
                        VStack(alignment: .leading, spacing: 12) {
                            historyVersion(entry.isLegacy ? "Transcript" : "Raw", text: entry.raw) { entry.copy() }
                            if let polished = entry.polished {
                                historyVersion("Polished", text: polished) { entry.copy(preferPolished: true) }
                            }
                        }
                        Divider()
                    }
                default:
                    Text("Your voice, wherever you write.").font(.title2).foregroundStyle(.secondary)
                    HStack { VStack(alignment:.leading) { Text("AI engine").font(.caption); Text(flow.provider.capitalized).font(.title2.bold()) }; Spacer(); VStack(alignment:.leading) { Text("Saved dictations").font(.caption); Text("\(flow.history.count)").font(.title2.bold()) } }.padding(18).background(Color.secondary.opacity(0.08),in:RoundedRectangle(cornerRadius:12))
                    Text(flow.shortcutHint).font(.headline); Button("Grant permissions") { flow.permissions() }.buttonStyle(.borderedProminent); Button("Start / stop test dictation") { flow.toggle() }; Text(flow.status).foregroundStyle(.secondary)
                    if !flow.transcript.isEmpty { Text(flow.transcript).textSelection(.enabled) }
                }
            }.padding(28).frame(maxWidth:.infinity,alignment:.leading) }
        }.frame(minWidth:740,minHeight:610).onChange(of:page) { _,_ in flow.capturingShortcut=false }.onAppear { flow.refreshIndicator() }.onDisappear { flow.capturingShortcut=false }
    }
}
@main struct BolDraftApp: App {
    @StateObject private var flow=Flow()
    @Environment(\.openWindow) private var openWindow
    var body: some Scene {
        WindowGroup("BolDraft", id: "dashboard") {
            Dashboard(flow: flow).onReceive(NotificationCenter.default.publisher(for: NSApplication.willTerminateNotification)) { _ in
                flow.stopForRecovery()
            }
        }
        MenuBarExtra("BolDraft", systemImage: "waveform") {
            Text(flow.status)
            if let entry = flow.history.first {
                Button(entry.isLegacy ? "Copy latest transcript" : "Copy latest raw") { entry.copy() }
                if entry.polished != nil {
                    Button("Copy latest polished") { entry.copy(preferPolished: true) }
                }
                Divider()
            }
            Button("Open dashboard") { openWindow(id: "dashboard"); NSApplication.shared.activate(ignoringOtherApps: true) }
            Button("Start / stop dictation") { flow.toggle() }
            Button("Show / hide indicator") { flow.showIndicator.toggle(); flow.refreshIndicator() }
            Button("Quit") { flow.stopForRecovery(); NSApplication.shared.terminate(nil) }
        }
    }
}
