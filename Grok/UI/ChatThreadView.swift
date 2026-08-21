import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ChatThreadView: View {
    @Bindable var conversation: Conversation
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var chatSession: ChatSession

    @State private var draft = ""
    @State private var titleDraft = ""
    @State private var userPinnedToBottom = true
    @State private var composerMode: ComposerMode = .chat
    @State private var imagineOptions = ImagineOptions.default
    @State private var pendingAttachments: [PendingAttachment] = []
    @State private var attachmentError: String?

    private let bottomID = "transcript-bottom"

    private var messages: [Message] {
        conversation.messages.sorted { $0.createdAt < $1.createdAt }
    }

    private var lastAssistantText: String {
        messages.last(where: { $0.role == .assistant })?.text ?? ""
    }

    var body: some View {
        Group {
            if messages.isEmpty {
                emptyState
            } else {
                transcript
            }
        }
        .navigationTitle("")
        .toolbar {
            ToolbarItem(placement: .principal) {
                TextField("New chat", text: $titleDraft)
                    .textFieldStyle(.roundedBorder)
                    .frame(minWidth: 140, maxWidth: 280)
                    .onSubmit(commitTitle)
            }
            ToolbarItemGroup(placement: .automatic) {
                ConversationToolbar(conversation: conversation)
                if let chip = chatSession.activityChip {
                    Text(chip)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.fill.quaternary, in: Capsule())
                }
            }
        }
        .onAppear {
            titleDraft = conversation.title
        }
        .onChange(of: conversation.title) { _, newValue in
            titleDraft = newValue
        }
        .onDisappear(perform: commitTitle)
    }

    private var emptyState: some View {
        VStack(spacing: 20) {
            Spacer()
            Text("Ask Grok")
                .font(.largeTitle.weight(.semibold))
            composer
                .frame(maxWidth: 640)
                .padding(.horizontal, 24)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var transcript: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 16) {
                        ForEach(messages, id: \.id) { message in
                            MessageBubbleView(
                                message: message,
                                attachmentsRoot: model.attachments.root,
                                isStreaming: isStreaming(message),
                                showCursor: showCursor(for: message),
                                onRetry: retryAction(for: message)
                            )
                            .onChange(of: message.text) { _, _ in
                                scrollIfPinned(proxy)
                            }
                            .onChange(of: message.reasoning) { _, _ in
                                scrollIfPinned(proxy)
                            }
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(bottomID)
                    }
                    .padding(20)
                    .frame(maxWidth: .infinity)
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
                .onChange(of: lastAssistantText) { _, _ in
                    scrollIfPinned(proxy)
                }
                .onChange(of: messages.count) { _, _ in
                    scrollIfPinned(proxy)
                }
                .onAppear {
                    scrollIfPinned(proxy)
                }
            }
            composer
                .padding(16)
                .background(.bar)
        }
    }

    private var composer: some View {
        ComposerView(
            text: $draft,
            mode: $composerMode,
            imagineOptions: $imagineOptions,
            pendingAttachments: pendingAttachments,
            attachmentError: attachmentError,
            isStreaming: chatSession.isStreaming,
            onSend: send,
            onStop: { chatSession.stop() },
            onAddFiles: importFiles,
            onRemoveAttachment: removeAttachment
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

    private func send() {
        guard !chatSession.isStreaming else { return }
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        switch composerMode {
        case .imagine:
            guard !trimmed.isEmpty else { return }
            draft = ""
            pendingAttachments = []
            attachmentError = nil
            userPinnedToBottom = true
            let options = imagineOptions
            Task {
                await chatSession.imagine(conversation: conversation, prompt: trimmed, options: options)
            }
        case .chat:
            let ids = pendingAttachments.map(\.id)
            guard !trimmed.isEmpty || !ids.isEmpty else { return }
            draft = ""
            pendingAttachments = []
            attachmentError = nil
            userPinnedToBottom = true
            Task {
                await chatSession.send(conversation: conversation, text: trimmed, attachmentIDs: ids)
            }
        }
    }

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
        let resolvedUTI = resolvedUTI(url: url, kind: kind, resourceUTI: uti)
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
            uti: resolvedUTI,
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

    private func retry() {
        guard !chatSession.isStreaming else { return }
        userPinnedToBottom = true
        Task {
            await chatSession.retry(conversation: conversation)
        }
    }

    private func commitTitle() {
        let trimmed = titleDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        let next = trimmed.isEmpty ? "New chat" : trimmed
        titleDraft = next
        guard next != conversation.title else { return }
        try? model.store.rename(conversation, title: next)
    }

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
