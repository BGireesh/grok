import Foundation
import SwiftData

@MainActor
final class ConversationStore {
    private let container: ModelContainer

    init(container: ModelContainer) {
        self.container = container
    }

    private var context: ModelContext {
        container.mainContext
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
}
