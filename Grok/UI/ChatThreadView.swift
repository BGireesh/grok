import AppKit
import Combine
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ChatThreadView: View {
    @Bindable var conversation: Conversation
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var chatSession: ChatSession
    @AppStorage(ReadingFont.storageKey) private var readingFontRaw = ReadingFont.serif.rawValue

    @State private var draft = ""
    @State private var userPinnedToBottom = true
    @State private var composerMode: ComposerMode = .chat
    @State private var imagineOptions = ImagineOptions.default
    @State private var pendingAttachments: [PendingAttachment] = []
    @State private var attachmentError: String?
    @State private var selection: UUID?
    @State private var reasoningExpanded: [UUID: Bool] = [:]
    @State private var findCursor = 0
    @State private var scrollTarget: UUID?
    @State private var scrollToBottomNonce = 0
    @State private var focusNonce = 0

    private let bottomID = UUID()

    private var readingFont: ReadingFont { ReadingFont.resolve(readingFontRaw) }

    private var messages: [Message] {
        conversation.messages.sorted { $0.createdAt < $1.createdAt }
    }

    private var acceptsKeys: Bool {
        model.overlay == nil && !model.showingMarketplace
    }

    private var browsing: Bool {
        model.focusRegion == .transcript && acceptsKeys && !model.findActive
    }

    /// Prompts are numbered so the rail carries real information about order.
    private var turnNumbers: [UUID: Int] {
        var result: [UUID: Int] = [:]
        var turn = 0
        for message in messages where message.role == .user {
            turn += 1
            result[message.id] = turn
        }
        return result
    }

    private var matchIDs: [UUID] {
        let query = model.findQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return [] }
        return messages
            .filter { MarkdownText.matchCount(in: $0.text, query: query) > 0 }
            .map(\.id)
    }

    var body: some View {
        VStack(spacing: 0) {
            if model.findActive {
                FindBar(
                    matchCount: matchIDs.count,
                    cursor: findCursor,
                    onNext: { stepMatch(1) },
                    onPrevious: { stepMatch(-1) }
                )
            }
            if messages.isEmpty {
                emptyState
            } else {
                transcript
            }
        }
        .navigationTitle(conversation.title)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                SessionBar(conversation: conversation)
            }
        }
        .background {
            LocalKeyMonitor(isActive: browsing, handler: handleBrowseKey)
        }
        .onAppear {
            selection = selection ?? messages.last?.id
        }
        .onReceive(model.signals) { signal in
            handle(signal)
        }
        .onChange(of: model.findQuery) { _, _ in
            findCursor = 0
        }
    }

    // MARK: Empty state

    private var emptyState: some View {
        VStack(spacing: 0) {
            Spacer()
            VStack(alignment: .leading, spacing: 22) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Ask Grok")
                        .font(Theme.display(34, .semibold))
                        .tracking(-0.9)
                        .foregroundStyle(Theme.ink)
                    Text("Driven by the keyboard. Nothing here needs a mouse.")
                        .font(readingFont.body(14))
                        .foregroundStyle(Theme.inkTertiary)
                }

                composer

                HStack(spacing: 18) {
                    primer("commands", Shortcut(.character("k")))
                    primer("chats", Shortcut(.character("p")))
                    primer("all shortcuts", Shortcut(.slash))
                    primer("browse replies", Shortcut(.escape, []))
                }
            }
            .frame(maxWidth: 660)
            .padding(.horizontal, 28)
            Spacer()
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func primer(_ label: String, _ shortcut: Shortcut) -> some View {
        HStack(spacing: 5) {
            ShortcutHint(shortcut: shortcut)
            Text(label)
                .font(Theme.labelSmall)
                .foregroundStyle(Theme.inkTertiary)
        }
    }

    // MARK: Transcript

    private var transcript: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(messages, id: \.id) { message in
                            MessageView(
                                message: message,
                                turnNumber: turnNumbers[message.id],
                                attachmentsRoot: model.attachments.root,
                                isStreaming: isStreaming(message),
                                showCursor: showCursor(for: message),
                                isSelected: browsing && selection == message.id,
                                readingFont: readingFont,
                                highlight: model.findActive ? model.findQuery : "",
                                onRetry: retryAction(for: message),
                                reasoningExpanded: reasoningBinding(message)
                            )
                            .id(message.id)
                            .onChange(of: message.text) { _, _ in scrollIfPinned(proxy) }
                            .onChange(of: message.reasoning) { _, _ in scrollIfPinned(proxy) }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(bottomID)
                    }
                    .padding(.vertical, 18)
                    .padding(.leading, 10)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onScrollGeometryChange(for: ScrollSnapshot.self) { geometry in
                    ScrollSnapshot(
                        distanceFromBottom: geometry.contentSize.height - geometry.visibleRect.maxY,
                        contentHeight: geometry.contentSize.height
                    )
                } action: { old, new in
                    updatePin(old: old, new: new)
                    if new.contentHeight > old.contentHeight {
                        scrollIfPinned(proxy)
                    }
                }
                .onChange(of: messages.count) { _, _ in scrollIfPinned(proxy) }
                .onChange(of: scrollTarget) { _, target in
                    guard let target else { return }
                    withAnimation(.easeOut(duration: 0.18)) {
                        proxy.scrollTo(target, anchor: .center)
                    }
                    scrollTarget = nil
                }
                .onChange(of: scrollToBottomNonce) { _, _ in
                    userPinnedToBottom = true
                    scrollIfPinned(proxy)
                }
                .onAppear { scrollIfPinned(proxy) }
            }

            composerTray
        }
    }

    private var composerTray: some View {
        VStack(spacing: 0) {
            Hairline()
            composer
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 14)
                .frame(maxWidth: .infinity)
        }
        .background(.bar)
    }

    private var composer: some View {
        ComposerView(
            text: $draft,
            mode: $composerMode,
            imagineOptions: $imagineOptions,
            pendingAttachments: pendingAttachments,
            attachmentError: attachmentError,
            isStreaming: chatSession.isStreaming,
            isBrowsing: browsing,
            readingFont: readingFont,
            onSend: send,
            onStop: { chatSession.stop() },
            onAddFiles: importFiles,
            onRemoveAttachment: removeAttachment,
            onBrowse: beginBrowsing,
            focusNonce: focusNonce,
            acceptsKeys: acceptsKeys
        )
    }

    // MARK: Signals

    private func handle(_ signal: UISignal) {
        switch signal {
        case .focusComposer:
            model.focusRegion = .composer
            focusNonce += 1
        case .beginBrowsing:
            beginBrowsing()
        case .scrollToLatest:
            scrollToBottomNonce += 1
            selection = messages.last?.id
        case .findNext:
            stepMatch(1)
        case .findPrevious:
            stepMatch(-1)
        case .injectComposer(let text):
            draft = text
            model.focusRegion = .composer
            focusNonce += 1
        case .attachFiles:
            let urls = AttachmentPicker.present()
            guard !urls.isEmpty else { return }
            importFiles(urls)
        case .clearAttachments:
            guard !pendingAttachments.isEmpty else {
                model.showToast("Nothing attached", symbol: "paperclip", tone: .bad)
                return
            }
            let count = pendingAttachments.count
            for item in pendingAttachments { removeAttachment(item.id) }
            attachmentError = nil
            model.showToast("Removed \(count) attachment\(count == 1 ? "" : "s")", symbol: "paperclip")
        case .toggleImagine:
            composerMode = composerMode == .chat ? .imagine : .chat
            model.showToast(
                composerMode == .imagine ? "Imagine mode" : "Chat mode",
                symbol: composerMode == .imagine ? "sparkles" : "text.alignleft"
            )
        case .cycleAspectRatio:
            let ratios = ImagineOptions.aspectRatios
            let current = ratios.firstIndex(of: imagineOptions.aspectRatio) ?? 0
            imagineOptions.aspectRatio = ratios[(current + 1) % ratios.count]
            model.showToast("Aspect \(imagineOptions.aspectRatio)", symbol: "aspectratio")
        case .cycleImageCount:
            imagineOptions.count = imagineOptions.count % 4 + 1
            model.showToast(
                "\(imagineOptions.count) image\(imagineOptions.count == 1 ? "" : "s")",
                symbol: "square.grid.2x2"
            )
        case .transcript(let action):
            perform(action)
        }
    }

    // MARK: Browse mode

    private func beginBrowsing() {
        if selection == nil || !messages.contains(where: { $0.id == selection }) {
            selection = messages.last?.id
        }
        model.focusTranscript()
        if let selection { scrollTarget = selection }
    }

    private func handleBrowseKey(_ stroke: KeyStroke) -> Bool {
        if stroke.token == .escape {
            model.focusComposer()
            return true
        }
        guard stroke.mods.subtracting(.shift).isEmpty,
              let action = TranscriptKeyMap.action(for: stroke.token, mods: stroke.mods)
        else { return false }
        perform(action)
        return true
    }

    private func perform(_ action: TranscriptAction) {
        switch action {
        case .next: moveSelection(1)
        case .previous: moveSelection(-1)
        case .top:
            selection = messages.first?.id
            scrollTarget = selection
        case .bottom:
            selection = messages.last?.id
            scrollTarget = selection
        case .copyMessage:
            guard let message = selectedMessage else { return }
            model.copy(message.text, note: "Copied message")
        case .copyCode:
            guard let message = selectedMessage else { return }
            let code = MarkdownText.blocks(message.text).compactMap { block -> String? in
                if case .code(_, let text) = block { return text }
                return nil
            }
            guard !code.isEmpty else {
                model.showToast("No code in this message", symbol: "curlybraces", tone: .bad)
                return
            }
            model.copy(code.joined(separator: "\n\n"), note: "Copied \(code.count) block\(code.count == 1 ? "" : "s")")
        case .toggleReasoning:
            guard let message = selectedMessage, !(message.reasoning ?? "").isEmpty else { return }
            reasoningExpanded[message.id] = !(reasoningExpanded[message.id] ?? false)
        case .openCitation:
            guard let message = selectedMessage,
                  let url = MessageView.citationURLs(message).first
            else {
                model.showToast("No sources on this message", symbol: "link", tone: .bad)
                return
            }
            NSWorkspace.shared.open(url)
        case .openAttachment:
            guard let attachment = firstImage else {
                model.showToast("No image on this message", symbol: "photo", tone: .bad)
                return
            }
            NSWorkspace.shared.open(model.attachments.root.appendingPathComponent(attachment.relativePath))
        case .saveAttachment:
            guard let attachment = firstImage else {
                model.showToast("No image on this message", symbol: "photo", tone: .bad)
                return
            }
            saveAttachment(attachment)
        case .regenerate:
            model.regenerate()
        case .editAndResend:
            guard let message = selectedMessage else { return }
            draft = message.text
            model.focusComposer()
        case .returnToComposer:
            model.focusComposer()
        }
    }

    /// Generated images come first: on an Imagine reply that is what `v` and `s`
    /// should reach for.
    private var firstImage: Attachment? {
        guard let message = selectedMessage else { return nil }
        return message.generatedImages.first
            ?? message.attachments.first { $0.kind == .image }
            ?? message.attachments.first
    }

    private func saveAttachment(_ attachment: Attachment) {
        let source = model.attachments.root.appendingPathComponent(attachment.relativePath)
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = attachment.filename
        if let type = UTType(filenameExtension: (attachment.filename as NSString).pathExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        do {
            try FileManager.default.copyItem(at: source, to: destination)
            model.showToast("Saved \(destination.lastPathComponent)", symbol: "square.and.arrow.down", tone: .good)
        } catch {
            model.showToast("Could not save that file", symbol: "exclamationmark.triangle", tone: .bad)
        }
    }

    private var selectedMessage: Message? {
        guard let selection else { return messages.last }
        return messages.first { $0.id == selection }
    }

    private func moveSelection(_ delta: Int) {
        guard !messages.isEmpty else { return }
        let current = messages.firstIndex { $0.id == selection } ?? messages.count - 1
        let next = min(max(current + delta, 0), messages.count - 1)
        selection = messages[next].id
        scrollTarget = messages[next].id
    }

    private func stepMatch(_ delta: Int) {
        let ids = matchIDs
        guard !ids.isEmpty else { return }
        findCursor = (findCursor + delta + ids.count) % ids.count
        scrollTarget = ids[findCursor]
        selection = ids[findCursor]
    }

    // MARK: Bindings

    private func reasoningBinding(_ message: Message) -> Binding<Bool> {
        Binding(
            get: {
                if let explicit = reasoningExpanded[message.id] { return explicit }
                return isStreaming(message) && !(message.reasoning ?? "").isEmpty
            },
            set: { reasoningExpanded[message.id] = $0 }
        )
    }

    private func isStreaming(_ message: Message) -> Bool {
        chatSession.isStreaming && message.status == .streaming
    }

    private func showCursor(for message: Message) -> Bool {
        guard isStreaming(message), message.role == .assistant else { return false }
        return messages.last?.id == message.id
    }

    private func retryAction(for message: Message) -> (() -> Void)? {
        guard message.role == .assistant,
              message.status == .error,
              messages.last?.id == message.id
        else { return nil }
        return retry
    }

    // MARK: Sending

    private func send() {
        guard !chatSession.isStreaming else { return }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        switch composerMode {
        case .imagine:
            guard !trimmed.isEmpty else { return }
            resetComposer()
            let options = imagineOptions
            Task {
                await chatSession.imagine(conversation: conversation, prompt: trimmed, options: options)
            }
        case .chat:
            let ids = pendingAttachments.map(\.id)
            guard !trimmed.isEmpty || !ids.isEmpty else { return }
            resetComposer()
            Task {
                await chatSession.send(conversation: conversation, text: trimmed, attachmentIDs: ids)
            }
        }
    }

    private func resetComposer() {
        draft = ""
        pendingAttachments = []
        attachmentError = nil
        userPinnedToBottom = true
    }

    private func retry() {
        guard !chatSession.isStreaming else { return }
        userPinnedToBottom = true
        Task {
            await chatSession.retry(conversation: conversation)
        }
    }

    // MARK: Attachments

    private func importFiles(_ urls: [URL]) {
        attachmentError = nil
        for url in urls {
            do {
                try importFile(url)
            } catch {
                attachmentError = error.localizedDescription
            }
        }
    }

    private func importFile(_ url: URL) throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }

        let values = try? url.resourceValues(forKeys: [.contentTypeKey, .fileSizeKey, .typeIdentifierKey])
        let uti = values?.contentType?.identifier ?? values?.typeIdentifier ?? ""
        let kind = AttachmentPrep.classify(url: url, uti: uti)
        let fileSize: Int
        if let size = values?.fileSize {
            fileSize = size
        } else if let attrs = try? FileManager.default.attributesOfItem(atPath: url.path),
                  let number = attrs[.size] as? NSNumber {
            fileSize = number.intValue
        } else {
            fileSize = 0
        }
        if let reason = AttachmentPrep.validate(url: url, kind: kind, fileSize: fileSize) {
            attachmentError = reason
            return
        }

        let id = UUID()
        let filename = url.lastPathComponent
        let resolved = resolvedUTI(url: url, kind: kind, resourceUTI: uti)
        let relative: String
        let byteSize: Int
        if kind == .image {
            let original = try Data(contentsOf: url)
            let scaled = AttachmentPrep.downscaleImageData(original)
            if scaled.count > AttachmentPrep.maxImageBytes {
                attachmentError = "Image is too large (max 20 MB)."
                return
            }
            relative = try model.attachments.write(
                conversationID: conversation.id,
                id: id,
                filename: filename,
                data: scaled
            )
            byteSize = scaled.count
        } else {
            let copied = try model.attachments.copyIn(
                conversationID: conversation.id,
                id: id,
                from: url
            )
            relative = copied.relativePath
            byteSize = copied.byteSize
        }

        let row = Attachment(
            id: id,
            filename: filename,
            uti: resolved,
            byteSize: byteSize,
            relativePath: relative,
            kindRaw: kind.rawValue
        )
        try model.store.insertAttachment(row)
        pendingAttachments.append(PendingAttachment(id: id, filename: filename, kind: kind))
    }

    private func removeAttachment(_ id: UUID) {
        pendingAttachments.removeAll { $0.id == id }
        if let row = try? model.store.attachments(ids: [id]).first {
            let path = model.attachments.root.appendingPathComponent(row.relativePath)
            try? model.store.deleteAttachment(row)
            try? FileManager.default.removeItem(at: path)
        }
    }

    private func resolvedUTI(url: URL, kind: AttachmentKind, resourceUTI: String) -> String {
        if !resourceUTI.isEmpty { return resourceUTI }
        if let type = UTType(filenameExtension: url.pathExtension) {
            return type.identifier
        }
        switch kind {
        case .image: return UTType.png.identifier
        case .text: return UTType.plainText.identifier
        case .pdf: return UTType.pdf.identifier
        case .other: return UTType.data.identifier
        }
    }

    // MARK: Scrolling

    private func scrollIfPinned(_ proxy: ScrollViewProxy) {
        guard userPinnedToBottom else { return }
        var transaction = Transaction()
        transaction.animation = nil
        withTransaction(transaction) {
            proxy.scrollTo(bottomID, anchor: .bottom)
        }
    }

    private func updatePin(old: ScrollSnapshot, new: ScrollSnapshot) {
        let growth = new.contentHeight - old.contentHeight
        let userOffset = new.distanceFromBottom - max(growth, 0)
        userPinnedToBottom = userOffset <= 40
    }
}

private struct ScrollSnapshot: Equatable {
    var distanceFromBottom: CGFloat
    var contentHeight: CGFloat
}
