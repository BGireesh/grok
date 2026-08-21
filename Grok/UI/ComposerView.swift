import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct ComposerView: View {
    @Binding var text: String
    @Binding var mode: ComposerMode
    @Binding var imagineOptions: ImagineOptions
    var pendingAttachments: [PendingAttachment]
    var attachmentError: String?
    var isStreaming: Bool
    var onSend: () -> Void
    var onStop: () -> Void
    var onAddFiles: ([URL]) -> Void
    var onRemoveAttachment: (UUID) -> Void

    @FocusState private var focused: Bool
    @State private var showingImagineOptions = false
    @State private var dropTargeted = false

    private var canSend: Bool {
        guard !isStreaming else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .imagine:
            return !trimmed.isEmpty
        case .chat:
            return !trimmed.isEmpty || !pendingAttachments.isEmpty
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Picker("Mode", selection: $mode) {
                    Text("Chat").tag(ComposerMode.chat)
                    Text("Imagine").tag(ComposerMode.imagine)
                }
                .pickerStyle(.segmented)
                .frame(maxWidth: 180)
                .labelsHidden()
                .accessibilityLabel("Mode")
                .disabled(isStreaming)

                Button(action: pickFiles) {
                    Image(systemName: "paperclip")
                }
                .buttonStyle(.borderless)
                .help("Attach files")
                .accessibilityLabel("Attach files")
                .disabled(isStreaming)

                if mode == .imagine {
                    Button {
                        showingImagineOptions.toggle()
                    } label: {
                        Image(systemName: "slider.horizontal.3")
                    }
                    .buttonStyle(.borderless)
                    .help("Imagine options")
                    .accessibilityLabel("Imagine options")
                    .popover(isPresented: $showingImagineOptions, arrowEdge: .top) {
                        imagineOptionsForm
                    }
                }

                Spacer(minLength: 0)
            }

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
                            .strokeBorder(dropTargeted ? Color.accentColor : Color(nsColor: .separatorColor))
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

            if !pendingAttachments.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(pendingAttachments) { item in
                            HStack(spacing: 4) {
                                Image(systemName: item.kind == .image ? "photo" : "doc")
                                Text(item.filename)
                                    .lineLimit(1)
                                Button {
                                    onRemoveAttachment(item.id)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                }
                                .buttonStyle(.borderless)
                                .accessibilityLabel("Remove \(item.filename)")
                            }
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                        }
                    }
                }
            }

            if let attachmentError, !attachmentError.isEmpty {
                Text(attachmentError)
                    .font(.caption)
                    .foregroundStyle(.red)
            }
        }
        .padding(.vertical, 2)
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted, perform: handleDrop)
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

    private var imagineOptionsForm: some View {
        Form {
            Picker("Aspect ratio", selection: $imagineOptions.aspectRatio) {
                ForEach(ImagineOptions.aspectRatios, id: \.self) { ratio in
                    Text(ratio).tag(ratio)
                }
            }
            Stepper(value: $imagineOptions.count, in: 1...4) {
                Text("Count: \(imagineOptions.count)")
            }
        }
        .formStyle(.grouped)
        .frame(width: 240)
        .padding()
    }

    private func sendIfPossible() {
        guard canSend else { return }
        onSend()
    }

    private func pickFiles() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            .png, .jpeg, .webP, .gif, .plainText, .utf8PlainText,
            .commaSeparatedText, .json, .pdf, UTType(filenameExtension: "md") ?? .plainText,
        ]
        panel.allowsOtherFileTypes = true
        guard panel.runModal() == .OK else { return }
        onAddFiles(panel.urls)
    }

    private func handleDrop(_ providers: [NSItemProvider]) -> Bool {
        let usable = providers.filter { $0.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) }
        guard !usable.isEmpty else { return false }
        for provider in usable {
            _ = provider.loadObject(ofClass: URL.self) { url, _ in
                guard let url else { return }
                Task { @MainActor in
                    onAddFiles([url])
                }
            }
        }
        return true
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
