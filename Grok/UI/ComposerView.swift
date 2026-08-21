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
    var isBrowsing: Bool
    var readingFont: ReadingFont
    var onSend: () -> Void
    var onStop: () -> Void
    var onAddFiles: ([URL]) -> Void
    var onRemoveAttachment: (UUID) -> Void
    /// Called when ⎋ is pressed with nothing to cancel — hands the keyboard to
    /// the transcript so single letters become navigation.
    var onBrowse: () -> Void
    /// Bumped from outside (⌘L, palette, new chat) to pull focus back here.
    var focusNonce: Int
    /// False while an overlay or sheet owns the keyboard.
    var acceptsKeys: Bool

    @FocusState private var focused: Bool
    @State private var showingImagineOptions = false
    @State private var dropTargeted = false

    private var canSend: Bool {
        guard !isStreaming else { return false }
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        switch mode {
        case .imagine: return !trimmed.isEmpty
        case .chat: return !trimmed.isEmpty || !pendingAttachments.isEmpty
        }
    }

    private var accent: Color {
        if dropTargeted { return Theme.teal }
        if mode == .imagine { return Theme.amber }
        return Theme.iris
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if !pendingAttachments.isEmpty {
                attachmentRow
            }
            if let attachmentError, !attachmentError.isEmpty {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .font(.system(size: 10))
                    Text(attachmentError).font(Theme.labelSmall)
                }
                .foregroundStyle(Theme.coral)
            }
            field
            controlRow
        }
        .onDrop(of: [UTType.fileURL], isTargeted: $dropTargeted, perform: handleDrop)
        .background {
            LocalKeyMonitor(isActive: focused && acceptsKeys, handler: handleKey)
        }
        .onAppear { focused = true }
        .onChange(of: isBrowsing) { _, browsing in
            if !browsing { focused = true }
        }
        .onChange(of: focusNonce) { _, _ in
            focused = true
        }
    }

    // MARK: Field

    private var field: some View {
        ZStack(alignment: .topLeading) {
            TextEditor(text: $text)
                .font(readingFont.body(14.5))
                .scrollContentBackground(.hidden)
                .padding(.horizontal, 11)
                .padding(.vertical, 10)
                .frame(minHeight: 62, maxHeight: 200)
                .focused($focused)

            if text.isEmpty {
                Text(placeholder)
                    .font(readingFont.body(14.5))
                    .foregroundStyle(Theme.inkTertiary)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 10)
                    .allowsHitTesting(false)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .fill(Theme.raised)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 13, style: .continuous)
                .strokeBorder(
                    focused || dropTargeted ? Theme.tint(accent, 0.55) : Theme.hairlineStrong,
                    lineWidth: focused || dropTargeted ? 1.5 : 1
                )
        }
        .overlay(alignment: .topTrailing) {
            if isBrowsing {
                HStack(spacing: 5) {
                    Keycap(glyph: "↩")
                    Text("write").font(Theme.labelSmall).foregroundStyle(Theme.inkTertiary)
                }
                .padding(9)
            }
        }
        .animation(.easeOut(duration: 0.15), value: focused)
        .animation(.easeOut(duration: 0.15), value: dropTargeted)
    }

    private var placeholder: String {
        switch mode {
        case .chat: "Ask anything. ⌘K for commands."
        case .imagine: "Describe the image you want."
        }
    }

    // MARK: Controls

    private var controlRow: some View {
        HStack(spacing: 8) {
            modeToggle

            KeyedIconButton(
                symbol: "paperclip",
                help: "Attach files",
                shortcut: Shortcut(.character("u")),
                action: pickFiles
            )
            .disabled(isStreaming)

            if mode == .imagine {
                KeyedIconButton(
                    symbol: "slider.horizontal.3",
                    help: "Image options",
                    isOn: showingImagineOptions
                ) {
                    showingImagineOptions.toggle()
                }
                .popover(isPresented: $showingImagineOptions, arrowEdge: .bottom) {
                    imagineOptionsForm
                }
            }

            Spacer(minLength: 8)

            if isStreaming {
                hint("stop", glyphs: ["⌘", "."])
            } else {
                hint("send", glyphs: ["↩"])
                hint("new line", glyphs: ["⇧", "↩"])
                hint("browse", glyphs: ["esc"])
            }

            sendButton
        }
    }

    private func hint(_ label: String, glyphs: [String]) -> some View {
        HStack(spacing: 3) {
            ForEach(glyphs, id: \.self) { Keycap(glyph: $0) }
            Text(label)
                .font(Theme.labelSmall)
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    private var modeToggle: some View {
        Button {
            withAnimation(.easeOut(duration: 0.14)) {
                mode = mode == .chat ? .imagine : .chat
            }
        } label: {
            HStack(spacing: 5) {
                Image(systemName: mode == .chat ? "text.alignleft" : "sparkles")
                    .font(.system(size: 10, weight: .semibold))
                Text(mode == .chat ? "Chat" : "Imagine")
                    .font(Theme.labelSmall)
            }
            .foregroundStyle(mode == .chat ? Theme.inkSecondary : Theme.amber)
            .padding(.horizontal, 8)
            .padding(.vertical, 4)
            .background {
                Capsule(style: .continuous)
                    .fill(mode == .chat ? Theme.hairline : Theme.tint(Theme.amber, 0.14))
                    .overlay {
                        Capsule(style: .continuous)
                            .strokeBorder(
                                mode == .chat ? .clear : Theme.tint(Theme.amber, 0.3),
                                lineWidth: 1
                            )
                    }
            }
        }
        .buttonStyle(.plain)
        .disabled(isStreaming)
        .help("Switch between chat and image generation  ⇧⌘I")
    }

    private var sendButton: some View {
        Button(action: isStreaming ? onStop : sendIfPossible) {
            HStack(spacing: 5) {
                Image(systemName: isStreaming ? "stop.fill" : "arrow.up")
                    .font(.system(size: 10.5, weight: .bold))
                Text(isStreaming ? "Stop" : "Send")
                    .font(.system(size: 12, weight: .semibold))
            }
            .foregroundStyle(isStreaming || canSend ? Color.white : Theme.inkTertiary)
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background {
                Capsule(style: .continuous)
                    .fill(isStreaming ? Theme.coral : (canSend ? accent : Theme.hairline))
            }
        }
        .buttonStyle(.plain)
        .disabled(!isStreaming && !canSend)
        .keyboardShortcut(.return, modifiers: .command)
        .help(isStreaming ? "Stop streaming  ⌘." : "Send  ↩")
    }

    private var imagineOptionsForm: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(text: "Image options")
            Picker("Aspect ratio", selection: $imagineOptions.aspectRatio) {
                ForEach(ImagineOptions.aspectRatios, id: \.self) { ratio in
                    Text(ratio).tag(ratio)
                }
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            Stepper(value: $imagineOptions.count, in: 1...4) {
                Text("Count: \(imagineOptions.count)")
                    .font(Theme.label)
            }
        }
        .frame(width: 230)
        .padding(14)
    }

    private var attachmentRow: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ForEach(pendingAttachments) { item in
                    HStack(spacing: 5) {
                        Image(systemName: item.kind == .image ? "photo" : "doc")
                            .font(.system(size: 9.5))
                        Text(item.filename)
                            .font(Theme.monoLabel)
                            .lineLimit(1)
                        Button {
                            onRemoveAttachment(item.id)
                        } label: {
                            Image(systemName: "xmark")
                                .font(.system(size: 8, weight: .bold))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Remove \(item.filename)")
                    }
                    .foregroundStyle(Theme.inkSecondary)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background {
                        Capsule(style: .continuous)
                            .fill(Theme.hairline)
                    }
                }
            }
        }
        .frame(height: 24)
    }

    // MARK: Keyboard

    private func handleKey(_ stroke: KeyStroke) -> Bool {
        switch stroke.token {
        case .escape:
            if isStreaming {
                onStop()
            } else {
                focused = false
                onBrowse()
            }
            return true
        case .ret:
            if stroke.mods.contains(.shift), !stroke.mods.contains(.command) {
                return false
            }
            guard canSend else { return false }
            onSend()
            return true
        default:
            return false
        }
    }

    private func sendIfPossible() {
        guard canSend else { return }
        onSend()
    }

    private func pickFiles() {
        let urls = AttachmentPicker.present()
        guard !urls.isEmpty else { return }
        onAddFiles(urls)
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

/// Shared open panel so the composer button and the ⌘U command behave the same.
enum AttachmentPicker {
    @MainActor
    static func present() -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = false
        panel.allowsMultipleSelection = true
        panel.allowedContentTypes = [
            .png, .jpeg, .webP, .gif, .plainText, .utf8PlainText,
            .commaSeparatedText, .json, .pdf, UTType(filenameExtension: "md") ?? .plainText,
        ]
        panel.allowsOtherFileTypes = true
        guard panel.runModal() == .OK else { return [] }
        return panel.urls
    }
}
