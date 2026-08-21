import Foundation

enum ComposerMode: Sendable, CaseIterable, Hashable {
    case chat
    case imagine
}

struct ImagineOptions: Codable, Equatable, Sendable {
    var aspectRatio: String
    var count: Int
    var modelID: String

    static let aspectRatios = ["1:1", "16:9", "9:16"]

    static let `default` = ImagineOptions(
        aspectRatio: "1:1",
        count: 1,
        modelID: ModelCatalog.fallbackImagine
    )
}

struct PendingAttachment: Identifiable, Equatable, Sendable {
    var id: UUID
    var filename: String
    var kind: AttachmentKind
}

enum ImagineTurn {
    static let placeholder = "Generating image…"

    static func encode(_ options: ImagineOptions) -> Data? {
        try? JSONEncoder().encode(options)
    }

    static func decode(_ data: Data?) -> ImagineOptions? {
        guard let data else { return nil }
        return try? JSONDecoder().decode(ImagineOptions.self, from: data)
    }

    static func isAssistant(_ message: Message) -> Bool {
        message.role == .assistant && message.text == placeholder
    }
}
