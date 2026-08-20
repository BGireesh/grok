import Foundation
import SwiftData

enum Role: String, Codable, Sendable {
    case user, assistant, system
}

enum MessageStatus: String, Codable, Sendable {
    case streaming, complete, error, cancelled
}

enum AttachmentKind: String, Codable, Sendable {
    case image, pdf, text, other
}

enum Effort: String, Codable, CaseIterable, Sendable {
    case none, low, medium, high, xhigh
}

@Model
final class Conversation {
    @Attribute(.unique) var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var modelID: String
    var effortRaw: String?
    var searchEnabled: Bool
    @Relationship(deleteRule: .cascade, inverse: \Message.conversation)
    var messages: [Message]

    var effort: Effort? {
        get { effortRaw.flatMap(Effort.init(rawValue:)) }
        set { effortRaw = newValue?.rawValue }
    }

    init(
        id: UUID = UUID(),
        title: String = "New chat",
        createdAt: Date = Date(),
        updatedAt: Date = Date(),
        modelID: String,
        effortRaw: String? = nil,
        searchEnabled: Bool = false,
        messages: [Message] = []
    ) {
        self.id = id
        self.title = title
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.modelID = modelID
        self.effortRaw = effortRaw
        self.searchEnabled = searchEnabled
        self.messages = messages
    }
}

@Model
final class Message {
    @Attribute(.unique) var id: UUID
    var roleRaw: String
    var createdAt: Date
    var statusRaw: String
    var text: String
    var reasoning: String?
    var citationsJSON: Data?
    var errorMessage: String?
    var encryptedReasoning: Data?
    var conversation: Conversation?
    @Relationship(deleteRule: .cascade, inverse: \Attachment.message)
    var attachments: [Attachment]
    @Relationship(deleteRule: .cascade, inverse: \Attachment.generatedFrom)
    var generatedImages: [Attachment]

    var role: Role {
        get { Role(rawValue: roleRaw) ?? .user }
        set { roleRaw = newValue.rawValue }
    }

    var status: MessageStatus {
        get { MessageStatus(rawValue: statusRaw) ?? .complete }
        set { statusRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        roleRaw: String,
        createdAt: Date = Date(),
        statusRaw: String,
        text: String = "",
        reasoning: String? = nil,
        citationsJSON: Data? = nil,
        errorMessage: String? = nil,
        encryptedReasoning: Data? = nil,
        conversation: Conversation? = nil,
        attachments: [Attachment] = [],
        generatedImages: [Attachment] = []
    ) {
        self.id = id
        self.roleRaw = roleRaw
        self.createdAt = createdAt
        self.statusRaw = statusRaw
        self.text = text
        self.reasoning = reasoning
        self.citationsJSON = citationsJSON
        self.errorMessage = errorMessage
        self.encryptedReasoning = encryptedReasoning
        self.conversation = conversation
        self.attachments = attachments
        self.generatedImages = generatedImages
    }
}

@Model
final class Attachment {
    @Attribute(.unique) var id: UUID
    var filename: String
    var uti: String
    var byteSize: Int
    var relativePath: String
    var kindRaw: String
    var message: Message?
    var generatedFrom: Message?

    var kind: AttachmentKind {
        get { AttachmentKind(rawValue: kindRaw) ?? .other }
        set { kindRaw = newValue.rawValue }
    }

    init(
        id: UUID = UUID(),
        filename: String,
        uti: String,
        byteSize: Int,
        relativePath: String,
        kindRaw: String,
        message: Message? = nil,
        generatedFrom: Message? = nil
    ) {
        self.id = id
        self.filename = filename
        self.uti = uti
        self.byteSize = byteSize
        self.relativePath = relativePath
        self.kindRaw = kindRaw
        self.message = message
        self.generatedFrom = generatedFrom
    }
}
