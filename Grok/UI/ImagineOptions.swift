import Foundation

enum ComposerMode: Sendable, CaseIterable, Hashable {
    case chat
    case imagine
}

struct ImagineOptions: Equatable, Sendable {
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
