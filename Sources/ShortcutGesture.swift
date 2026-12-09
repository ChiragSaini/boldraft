import Foundation

// Pure gesture state machine, independent of AppKit.
struct ShortcutGesture {
    enum Action: Equatable { case start, stop, toggle }
    var down = false
    var firstRelease: TimeInterval?
    var ownsHold = false
    var pressedAt: TimeInterval = 0
    mutating func reset() { self = ShortcutGesture() }
    mutating func event(pressed: Bool, time: TimeInterval, mode: String, interval: Double) -> Action? {
        guard pressed != down else { return nil }
        down = pressed
        if mode == "tapToggle" { return pressed ? nil : .toggle }

        if pressed {
            pressedAt = time
            if mode == "hold" { ownsHold = true; return .start }
            if let firstRelease, time >= firstRelease, time - firstRelease <= interval {
                self.firstRelease = nil
                ownsHold = true; return .start
            }
            firstRelease = nil
        } else {
            if ownsHold { ownsHold = false; firstRelease = nil; return .stop }
            if mode != "hold" && time - pressedAt <= interval { firstRelease = time } else { firstRelease = nil }
        }
        return nil
    }
}

struct ShortcutBinding {
    let enabled: Bool
    let kind: String
    let code: Int
    let modifiers: Int
    let mode: String
}

// Separate gesture states; only the recording owner can stop its session.
struct ShortcutRouter {
    private var gestures = [ShortcutGesture(), ShortcutGesture()]
    private(set) var owner: Int?
    mutating func reset() { self = ShortcutRouter() }
    mutating func clearOwner() { owner = nil; gestures = [ShortcutGesture(), ShortcutGesture()] }
    mutating func event(bindings: [ShortcutBinding], kind: String, code: Int, modifiers: Int, pressed: Bool, time: Double, interval: Double, recording: Bool, busy: Bool) -> (slot: Int, action: ShortcutGesture.Action)? {
        for i in bindings.indices {
            let b = bindings[i]
            guard b.enabled, b.kind == kind, b.code == code else { continue }
            guard !pressed || b.modifiers == modifiers else { continue }
            if !pressed && !gestures[i].down { continue }
            if let owner, owner != i { continue }
            if busy && !recording { gestures[i].reset(); continue }
            if recording && owner == nil { continue }
            guard let action = gestures[i].event(pressed: pressed,time:time,mode:b.mode,interval:interval) else { return nil }
            switch action {
            case .start, .toggle:
                if recording {
                    if action == .toggle && owner == i { clearOwner(); return (i,.stop) }
                    return nil
                }
                guard !busy else { return nil }
                owner = i; gestures[1-i].reset(); return (i,.start)
            case .stop:
                guard owner == i && recording else { return nil }
                clearOwner(); return (i,.stop)
            }
        }
        return nil
    }
}
