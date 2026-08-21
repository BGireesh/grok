import AppKit
import SwiftUI

/// A window-local key handler that is live only while `isActive`.
///
/// SwiftUI's `onKeyPress` does not reliably reach a focused `TextEditor` or an
/// unfocusable scroll view, so the composer and the transcript browse mode both
/// take their keys here. Exactly one monitor is active at a time.
struct LocalKeyMonitor: NSViewRepresentable {
    var isActive: Bool
    /// Return true to swallow the event.
    var handler: (KeyStroke) -> Bool

    func makeNSView(context: Context) -> NSView {
        context.coordinator.install()
        return NSView(frame: .zero)
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isActive = isActive
        context.coordinator.handler = handler
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(isActive: isActive, handler: handler)
    }

    @MainActor
    final class Coordinator {
        var isActive: Bool
        var handler: (KeyStroke) -> Bool
        private var monitor: Any?

        init(isActive: Bool, handler: @escaping (KeyStroke) -> Bool) {
            self.isActive = isActive
            self.handler = handler
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isActive else { return event }
                guard let stroke = KeyStroke(event: event) else { return event }
                return self.handler(stroke) ? nil : event
            }
        }

        func remove() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        // Teardown happens in `dismantleNSView`; a nonisolated deinit cannot
        // touch the monitor safely under strict concurrency.
    }
}

/// A decoded key press: the character or special key, plus its modifiers.
struct KeyStroke: Equatable {
    var token: KeyToken
    var mods: KeyMods
    /// True when the character arrived shifted, e.g. `G` rather than `g`.
    var isUppercase: Bool

    init?(event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        var mods: KeyMods = []
        if flags.contains(.command) { mods.insert(.command) }
        if flags.contains(.shift) { mods.insert(.shift) }
        if flags.contains(.option) { mods.insert(.option) }
        if flags.contains(.control) { mods.insert(.control) }
        self.mods = mods

        switch event.keyCode {
        case 36, 76:
            token = .ret
            isUppercase = false
            return
        case 53:
            token = .escape
            isUppercase = false
            return
        case 51:
            token = .delete
            isUppercase = false
            return
        case 48:
            token = .tab
            isUppercase = false
            return
        case 126:
            token = .up
            isUppercase = false
            return
        case 125:
            token = .down
            isUppercase = false
            return
        case 123:
            token = .left
            isUppercase = false
            return
        case 124:
            token = .right
            isUppercase = false
            return
        default:
            break
        }

        guard let characters = event.charactersIgnoringModifiers, let first = characters.first else {
            return nil
        }
        if first == " " {
            token = .space
            isUppercase = false
            return
        }
        if first == "/" {
            token = .slash
            isUppercase = false
            return
        }
        if let digit = first.wholeNumberValue, first.isNumber {
            token = .digit(digit)
            isUppercase = false
            return
        }
        isUppercase = first.isUppercase
        token = .character(Character(first.lowercased()))
    }

    init(token: KeyToken, mods: KeyMods = [], isUppercase: Bool = false) {
        self.token = token
        self.mods = mods
        self.isUppercase = isUppercase
    }

    var hasNoModifiers: Bool {
        mods.subtracting(.shift).isEmpty
    }
}
