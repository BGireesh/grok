import Foundation
import SwiftData

enum NewChatDefaults {
    static let modelIDKey = "defaultModelID"
    static let effortKey = "defaultEffort"
    static let searchEnabledKey = "defaultSearchEnabled"

    static func modelID(in defaults: UserDefaults = .standard) -> String {
        let value = defaults.string(forKey: modelIDKey)?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? "grok-4.6" : value
    }

    static func effort(in defaults: UserDefaults = .standard) -> Effort? {
        guard let raw = defaults.string(forKey: effortKey) else { return .high }
        return Effort(rawValue: raw)
    }

    static func searchEnabled(in defaults: UserDefaults = .standard) -> Bool {
        guard defaults.object(forKey: searchEnabledKey) != nil else { return false }
        return defaults.bool(forKey: searchEnabledKey)
    }
}

@MainActor
final class ConversationStore {
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext {
        container.mainContext
    }

    func create(defaults: UserDefaults = .standard) throws -> Conversation {
        let modelID = NewChatDefaults.modelID(in: defaults)
        var effort = NewChatDefaults.effort(in: defaults)
        let allowed = EffortRules.allowed(for: modelID)
        if allowed.isEmpty {
            effort = nil
        } else if let current = effort, !allowed.contains(current) {
            effort = EffortRules.default(for: modelID)
        }
        return try create(
            modelID: modelID,
            effort: effort,
            searchEnabled: NewChatDefaults.searchEnabled(in: defaults)
        )
    }

    func create(modelID: String, effort: Effort?, searchEnabled: Bool) throws -> Conversation {
        let now = Date()
        let conversation = Conversation(
            id: UUID(),
            title: "New chat",
            createdAt: now,
            updatedAt: now,
            modelID: modelID,
            effortRaw: effort?.rawValue,
            searchEnabled: searchEnabled
        )
        context.insert(conversation)
        try context.save()
        return conversation
    }

    func allNewestFirst() throws -> [Conversation] {
        let descriptor = FetchDescriptor<Conversation>(
            sortBy: [SortDescriptor(\.updatedAt, order: .reverse)]
        )
        return try context.fetch(descriptor)
    }

    func conversation(id: UUID) throws -> Conversation? {
        let target = id
        var descriptor = FetchDescriptor<Conversation>(
            predicate: #Predicate { $0.id == target }
        )
        descriptor.fetchLimit = 1
        return try context.fetch(descriptor).first
    }

    func rename(_ conversation: Conversation, title: String) throws {
        conversation.title = title
        conversation.updatedAt = Date()
        try context.save()
    }

    func delete(_ conversation: Conversation, files: AttachmentStore) throws {
        let id = conversation.id
        context.delete(conversation)
        try context.save()
        try files.deleteAll(conversationID: id)
    }

    func appendMessage(
        to conversation: Conversation,
        role: Role,
        text: String,
        status: MessageStatus,
        reasoning: String? = nil,
        citationsJSON: Data? = nil,
        errorMessage: String? = nil,
        encryptedReasoning: Data? = nil
    ) throws -> Message {
        let message = Message(
            id: UUID(),
            roleRaw: role.rawValue,
            createdAt: Date(),
            statusRaw: status.rawValue,
            text: text,
            reasoning: reasoning,
            citationsJSON: citationsJSON,
            errorMessage: errorMessage,
            encryptedReasoning: encryptedReasoning,
            conversation: conversation
        )
        conversation.messages.append(message)
        conversation.updatedAt = Date()
        context.insert(message)
        try context.save()
        return message
    }

    func save() throws {
        try context.save()
    }

    func attachments(ids: [UUID]) throws -> [Attachment] {
        var result: [Attachment] = []
        for id in ids {
            let target = id
            var descriptor = FetchDescriptor<Attachment>(
                predicate: #Predicate { $0.id == target }
            )
            descriptor.fetchLimit = 1
            if let row = try context.fetch(descriptor).first {
                result.append(row)
            }
        }
        return result
    }

    func insertAttachment(_ attachment: Attachment) throws {
        context.insert(attachment)
        try context.save()
    }

    func deleteAttachment(_ attachment: Attachment) throws {
        context.delete(attachment)
        try context.save()
    }
}
