import AppKit
import ApplicationServices
import Carbon
import OSLog

@MainActor enum TextInsertion {
    enum Destination {
        case local(editor: NSTextView, delegate: ObjectIdentifier?, selection: NSRange)
        case external(app: NSRunningApplication, field: AXUIElement, selection: CFRange)
    }

    enum Result: Equatable {
        case inserted
        case pasteRequested
        case focusChanged
        case noInput
        case permissionRequired
        case unconfirmed
    }

    private static let log = Logger(subsystem: "local.voiceflow.mac", category: "TextInsertion")

    static func destination() -> Destination? {
        guard let app = NSWorkspace.shared.frontmostApplication else { return nil }
        if app.processIdentifier == ProcessInfo.processInfo.processIdentifier {
            guard let editor = NSApp.keyWindow?.firstResponder as? NSTextView, editor.isEditable else { return nil }
            return .local(editor: editor, delegate: editor.delegate.map(ObjectIdentifier.init), selection: editor.selectedRange())
        }
        guard AXIsProcessTrusted(), let field = focusedElement(in: app), let selection = selectedRange(in: field) else { return nil }
        var subrole: CFTypeRef?
        AXUIElementCopyAttributeValue(field, kAXSubroleAttribute as CFString, &subrole)
        guard subrole as? String != kAXSecureTextFieldSubrole else { return nil }
        return .external(app: app, field: field, selection: selection)
    }

    static func insert(_ text: String, into destination: Destination?) -> Result {
        guard let destination else { return AXIsProcessTrusted() ? .noInput : .permissionRequired }
        switch destination {
        case let .local(editor, delegate, selection):
            guard NSWorkspace.shared.frontmostApplication?.processIdentifier == ProcessInfo.processInfo.processIdentifier,
                  NSApp.keyWindow?.firstResponder === editor,
                  editor.delegate.map(ObjectIdentifier.init) == delegate,
                  editor.selectedRange() == selection, editor.isEditable else { return .focusChanged }
            let handled = NSApp.sendAction(#selector(NSText.paste(_:)), to: nil, from: nil)
            return handled ? .pasteRequested : .unconfirmed
        case let .external(app, field, selection):
            guard isFrontmost(app), let focused = focusedElement(in: app), CFEqual(focused, field),
                  let current = selectedRange(in: focused), current.location == selection.location,
                  current.length == selection.length else { return .focusChanged }
            return insert(text, into: app, field: focused)
        }
    }

    private static func insert(_ text: String, into target: NSRunningApplication, field: AXUIElement) -> Result {
        // Use the usual keyboard event route so browsers and custom editors handle
        // the paste in the same responder that receives a physical Command-V.
        if CGPreflightPostEventAccess() {
            guard let source = CGEventSource(stateID: .privateState),
                  let down = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
                  let up = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false)
            else { return .unconfirmed }
            guard isFrontmost(target) else { return .focusChanged }
            down.flags = .maskCommand
            up.flags = .maskCommand
            down.post(tap: .cghidEventTap)
            up.post(tap: .cghidEventTap)
            log.notice("Command-V posted for \(target.bundleIdentifier ?? "unknown app", privacy: .public)")
            return .pasteRequested
        }

        guard AXIsProcessTrusted() else { return .permissionRequired }
        var settable: DarwinBoolean = false
        let attribute = kAXSelectedTextAttribute as CFString
        guard AXUIElementIsAttributeSettable(field, attribute, &settable) == .success, settable.boolValue
        else { return .permissionRequired }
        guard isFrontmost(target) else { return .focusChanged }
        let before = selectedRange(in: field)
        let result = AXUIElementSetAttributeValue(field, attribute, text as CFString)
        log.notice("Accessibility insertion for \(target.bundleIdentifier ?? "unknown app", privacy: .public) returned \(result.rawValue, privacy: .public)")
        guard result == .success, let before, let after = selectedRange(in: field) else { return .unconfirmed }
        let expected = CFRange(location: before.location + text.utf16.count, length: 0)
        return after.location == expected.location && after.length == expected.length ? .inserted : .unconfirmed
    }

    private static func isFrontmost(_ app: NSRunningApplication) -> Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == app.processIdentifier
    }

    private static func selectedRange(in field: AXUIElement) -> CFRange? {
        var value: CFTypeRef?
        guard AXUIElementCopyAttributeValue(field, kAXSelectedTextRangeAttribute as CFString, &value) == .success,
              let value, CFGetTypeID(value) == AXValueGetTypeID()
        else { return nil }
        var range = CFRange()
        guard AXValueGetValue(value as! AXValue, .cfRange, &range), range.location >= 0 else { return nil }
        return range
    }

    private static func focusedElement(in target: NSRunningApplication) -> AXUIElement? {
        let app = AXUIElementCreateApplication(target.processIdentifier)
        AXUIElementSetMessagingTimeout(app, 0.2)
        var element: CFTypeRef?
        guard AXUIElementCopyAttributeValue(app, kAXFocusedUIElementAttribute as CFString, &element) == .success,
              let element, CFGetTypeID(element) == AXUIElementGetTypeID()
        else { return nil }
        let field = element as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.2)
        return field
    }
}
