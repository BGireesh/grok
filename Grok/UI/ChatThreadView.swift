import SwiftData
import SwiftUI

struct ChatThreadView: View {
    @Bindable var conversation: Conversation
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var chatSession: ChatSession

    @State private var draft = ""
    @State private var titleDraft = ""
    @State private var userPinnedToBottom = true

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
                ConversationToolbar()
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
            ComposerView(
                text: $draft,
                isStreaming: chatSession.isStreaming,
                onSend: send,
                onStop: { chatSession.stop() }
            )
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
            ComposerView(
                text: $draft,
                isStreaming: chatSession.isStreaming,
                onSend: send,
                onStop: { chatSession.stop() }
            )
            .padding(16)
            .background(.bar)
        }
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
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !chatSession.isStreaming else { return }
        draft = ""
        userPinnedToBottom = true
        Task {
            await chatSession.send(conversation: conversation, text: trimmed, attachmentIDs: [])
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
        if new.distanceFromBottom <= 40 {
            userPinnedToBottom = true
            return
        }
        let contentGrew = new.contentHeight > old.contentHeight + 1
        if contentGrew, userPinnedToBottom {
            return
        }
        userPinnedToBottom = false
    }
}

struct ConversationToolbar: View {
    var body: some View {
        HStack {
            EmptyView()
        }
    }
}

private struct ScrollSnapshot: Equatable {
    var distanceFromBottom: CGFloat
    var contentHeight: CGFloat
}
