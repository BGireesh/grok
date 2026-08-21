import AppKit
import Combine
import Foundation
import SwiftUI

/// The one overlay that can be open at a time. Because there is only ever one,
/// ⎋ has a single unambiguous meaning everywhere in the app.
enum OverlayKind: String, Identifiable, Hashable, Sendable {
    case commandPalette
    case quickSwitcher
    case modelPicker
    case shortcuts
    case rename

    var id: String { rawValue }
}

/// Which region owns the keyboard. In `.transcript`, single letters navigate.
enum FocusRegion: String, Hashable, Sendable {
    case composer
    case transcript
}

/// A lightweight projection of a conversation, so command surfaces can list and
/// jump between chats without touching SwiftData.
struct ConversationDigest: Identifiable, Equatable, Sendable {
    var id: UUID
    var title: String
    var updatedAt: Date
    var modelID: String
    var messageCount: Int
    var preview: String
}

struct ToastMessage: Identifiable, Equatable, Sendable {
    enum Tone: Sendable { case neutral, good, bad }
    var id = UUID()
    var text: String
    var symbol: String
    var tone: Tone = .neutral
}

/// One-shot instructions aimed at whichever view owns the relevant focus.
enum UISignal: Equatable, Sendable {
    case focusComposer
    case beginBrowsing
    case scrollToLatest
    case findNext
    case findPrevious
    case injectComposer(String)
    case attachFiles
    case clearAttachments
    case toggleImagine
    case cycleAspectRatio
    case cycleImageCount
    case transcript(TranscriptAction)
}

@MainActor
extension AppModel {
    // MARK: Selection

    var selectedDigest: ConversationDigest? {
        guard let id = selectedConversationID else { return digests.first }
        return digests.first { $0.id == id } ?? digests.first
    }

    var selectedIndex: Int? {
        guard let id = selectedDigest?.id else { return nil }
        return digests.firstIndex { $0.id == id }
    }

    func selectedConversation() -> Conversation? {
        guard let id = selectedDigest?.id else { return nil }
        return try? store.conversation(id: id)
    }

    func select(id: UUID) {
        guard selectedConversationID != id else { return }
        selectedConversationID = id
        findActive = false
        findQuery = ""
        focusComposer()
    }

    func selectChat(at index: Int) {
        guard digests.indices.contains(index) else { return }
        select(id: digests[index].id)
    }

    func stepSelection(by offset: Int) {
        guard !digests.isEmpty else { return }
        let current = selectedIndex ?? 0
        let next = min(max(current + offset, 0), digests.count - 1)
        guard next != current else { return }
        select(id: digests[next].id)
    }

    // MARK: Conversation lifecycle

    func newChat() {
        createChat()
        focusComposer()
    }

    func deleteSelectedChat() {
        guard let index = selectedIndex, let conversation = selectedConversation() else { return }
        let title = conversation.title
        let survivor = digests.indices.contains(index + 1)
            ? digests[index + 1].id
            : (index > 0 ? digests[index - 1].id : nil)
        do {
            try store.delete(conversation, files: attachments)
            selectedConversationID = survivor
            showToast("Deleted “\(title)”", symbol: "trash")
        } catch {
            showToast("Could not delete that chat", symbol: "exclamationmark.triangle", tone: .bad)
        }
    }

    func renameSelected(to title: String) {
        guard let conversation = selectedConversation() else { return }
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        try? store.rename(conversation, title: trimmed.isEmpty ? "New chat" : trimmed)
    }

    // MARK: Session controls

    func setModel(_ id: String) {
        guard let conversation = selectedConversation() else { return }
        conversation.modelID = id
        let allowed = EffortRules.allowed(for: id)
        if allowed.isEmpty {
            conversation.effort = nil
        } else if let current = conversation.effort, !allowed.contains(current) {
            conversation.effort = EffortRules.default(for: id)
        } else if conversation.effort == nil {
            conversation.effort = EffortRules.default(for: id)
        }
        try? store.save()
        showToast(id, symbol: "cpu")
    }

    func cycleEffort() {
        guard let conversation = selectedConversation() else { return }
        let allowed = EffortRules.allowed(for: conversation.modelID)
        guard !allowed.isEmpty else {
            showToast("\(conversation.modelID) has no effort levels", symbol: "minus.circle")
            return
        }
        let current = conversation.effort.flatMap { allowed.firstIndex(of: $0) } ?? -1
        let next = allowed[(current + 1) % allowed.count]
        conversation.effort = next
        try? store.save()
        showToast("Effort \(next.label)", symbol: "gauge.with.dots.needle.67percent")
    }

    func toggleLiveSearch() {
        guard let conversation = selectedConversation() else { return }
        conversation.searchEnabled.toggle()
        try? store.save()
        showToast(
            conversation.searchEnabled ? "Live search on" : "Live search off",
            symbol: conversation.searchEnabled ? "globe" : "globe.badge.chevron.backward"
        )
    }

    func stopStreaming() {
        chatSession.stop()
    }

    func regenerate() {
        guard let conversation = selectedConversation(), !chatSession.isStreaming else { return }
        Task { await chatSession.retry(conversation: conversation) }
    }

    // MARK: Clipboard and export

    func copyLastReply() {
        guard let conversation = selectedConversation() else { return }
        let ordered = conversation.messages.sorted { $0.createdAt < $1.createdAt }
        guard let reply = ordered.last(where: { $0.role == .assistant }), !reply.text.isEmpty else {
            showToast("No reply to copy yet", symbol: "text.badge.xmark", tone: .bad)
            return
        }
        copy(reply.text, note: "Copied reply")
    }

    func copyTranscript() {
        guard let conversation = selectedConversation() else { return }
        copy(markdown(for: conversation), note: "Copied transcript")
    }

    func exportTranscript() {
        guard let conversation = selectedConversation() else { return }
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.allowedContentTypes = [.init(filenameExtension: "md") ?? .plainText]
        panel.nameFieldStringValue = ConversationMarkdown.filename(for: conversation.title) + ".md"
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try markdown(for: conversation).write(to: url, atomically: true, encoding: .utf8)
            showToast("Exported \(url.lastPathComponent)", symbol: "square.and.arrow.down", tone: .good)
        } catch {
            showToast("Could not write that file", symbol: "exclamationmark.triangle", tone: .bad)
        }
    }

    func copy(_ text: String, note: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        showToast(note, symbol: "doc.on.doc", tone: .good)
    }

    private func markdown(for conversation: Conversation) -> String {
        let ordered = conversation.messages.sorted { $0.createdAt < $1.createdAt }
        return ConversationMarkdown.render(
            title: conversation.title,
            modelID: conversation.modelID,
            turns: ConversationMarkdown.turns(from: ordered)
        )
    }

    // MARK: Appearance and layout

    func cycleAppearance() {
        let all = AppearanceSetting.allCases
        let raw = UserDefaults.standard.string(forKey: "appearance") ?? AppearanceSetting.system.rawValue
        let current = all.firstIndex(where: { $0.rawValue == raw }) ?? 0
        let next = all[(current + 1) % all.count]
        UserDefaults.standard.set(next.rawValue, forKey: "appearance")
        showToast("Appearance: \(next.title)", symbol: "circle.lefthalf.filled")
    }

    func toggleSidebar() {
        sidebarVisible.toggle()
    }

    // MARK: Overlays and focus

    func present(_ kind: OverlayKind) {
        overlay = kind
    }

    func toggle(_ kind: OverlayKind) {
        overlay = overlay == kind ? nil : kind
    }

    func dismissOverlay() {
        overlay = nil
    }

    func focusComposer() {
        focusRegion = .composer
        signals.send(.focusComposer)
    }

    func focusTranscript() {
        focusRegion = .transcript
    }

    func beginFind() {
        findActive = true
    }

    func endFind() {
        findActive = false
        findQuery = ""
        focusComposer()
    }

    // MARK: Toast

    func showToast(_ text: String, symbol: String, tone: ToastMessage.Tone = .neutral) {
        toastTask?.cancel()
        toast = ToastMessage(text: text, symbol: symbol, tone: tone)
        toastTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(2.2))
            guard !Task.isCancelled else { return }
            self?.toast = nil
        }
    }

    // MARK: Digest sync

    func syncDigests(_ conversations: [Conversation]) {
        let next = conversations.map { conversation -> ConversationDigest in
            let ordered = conversation.messages.sorted { $0.createdAt < $1.createdAt }
            let preview = ordered.last(where: { !$0.text.isEmpty })?.text ?? ""
            return ConversationDigest(
                id: conversation.id,
                title: conversation.title,
                updatedAt: conversation.updatedAt,
                modelID: conversation.modelID,
                messageCount: ordered.count,
                preview: String(preview.prefix(140))
                    .split(whereSeparator: \.isWhitespace)
                    .joined(separator: " ")
            )
        }
        guard next != digests else { return }
        digests = next
    }
}

extension Effort {
    var label: String {
        switch self {
        case .none: "None"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "xHigh"
        }
    }

    /// Position on the effort ladder, used to draw the stepped indicator.
    var rung: Int {
        switch self {
        case .none: 0
        case .low: 1
        case .medium: 2
        case .high: 3
        case .xhigh: 4
        }
    }
}
