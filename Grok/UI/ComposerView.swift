import AppKit
import SwiftUI

struct ComposerView: View {
    @Binding var text: String
    var isStreaming: Bool
    var onSend: () -> Void
    var onStop: () -> Void

    @FocusState private var focused: Bool

    private var canSend: Bool {
        !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !isStreaming
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextEditor(text: $text)
                .font(.body)
                .scrollContentBackground(.hidden)
                .padding(8)
                .frame(minHeight: 56, maxHeight: 160)
                .focused($focused)
                .onKeyPress(.return, phases: .down) { press in
                    if press.modifiers.contains(.shift) {
                        return .ignored
                    }
                    guard canSend else { return .ignored }
                    onSend()
                    return .handled
                }
                .onKeyPress(.escape, phases: .down) { _ in
                    guard isStreaming else { return .ignored }
                    onStop()
                    return .handled
                }
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(.separator)
                )

            if isStreaming {
                Button("Stop", action: onStop)
                    .keyboardShortcut(.cancelAction)
            } else {
                Button("Send", action: sendIfPossible)
                    .keyboardShortcut(.return, modifiers: .command)
                    .disabled(!canSend)
            }
        }
        .background {
            ComposerKeyMonitor(
                isFocused: focused,
                isStreaming: isStreaming,
                canSend: canSend,
                onSend: sendIfPossible,
                onStop: onStop
            )
        }
        .onAppear { focused = true }
    }

    private func sendIfPossible() {
        guard canSend else { return }
        onSend()
    }
}

private struct ComposerKeyMonitor: NSViewRepresentable {
    var isFocused: Bool
    var isStreaming: Bool
    var canSend: Bool
    var onSend: () -> Void
    var onStop: () -> Void

    func makeNSView(context: Context) -> NSView {
        context.coordinator.install()
        return NSView()
    }

    func updateNSView(_ nsView: NSView, context: Context) {
        context.coordinator.isFocused = isFocused
        context.coordinator.isStreaming = isStreaming
        context.coordinator.canSend = canSend
        context.coordinator.onSend = onSend
        context.coordinator.onStop = onStop
    }

    static func dismantleNSView(_ nsView: NSView, coordinator: Coordinator) {
        coordinator.remove()
    }

    func makeCoordinator() -> Coordinator {
        Coordinator(
            isFocused: isFocused,
            isStreaming: isStreaming,
            canSend: canSend,
            onSend: onSend,
            onStop: onStop
        )
    }

    final class Coordinator {
        var isFocused: Bool
        var isStreaming: Bool
        var canSend: Bool
        var onSend: () -> Void
        var onStop: () -> Void
        private var monitor: Any?

        init(
            isFocused: Bool,
            isStreaming: Bool,
            canSend: Bool,
            onSend: @escaping () -> Void,
            onStop: @escaping () -> Void
        ) {
            self.isFocused = isFocused
            self.isStreaming = isStreaming
            self.canSend = canSend
            self.onSend = onSend
            self.onStop = onStop
        }

        func install() {
            guard monitor == nil else { return }
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
                guard let self, self.isFocused else { return event }
                if event.keyCode == 53 {
                    guard self.isStreaming else { return event }
                    self.onStop()
                    return nil
                }
                guard event.keyCode == 36 || event.keyCode == 76 else { return event }
                let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
                if mods.contains(.shift), !mods.contains(.command) {
                    return event
                }
                guard self.canSend else { return event }
                self.onSend()
                return nil
            }
        }

        func remove() {
            if let monitor {
                NSEvent.removeMonitor(monitor)
                self.monitor = nil
            }
        }

        deinit {
            remove()
        }
    }
}
