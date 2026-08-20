import Foundation

struct ModelInfo: Equatable, Sendable {
    var id: String
    var kind: Kind
    enum Kind: Equatable, Sendable { case chat, image, other }
}

enum ModelCatalog {
    static let fallbackChat = ["grok-4.6", "grok-4.5", "grok-4.3", "grok-build-0.1"]
    static let fallbackImagine = "grok-imagine-image"

    static func parse(json: Data) -> [ModelInfo] {
        guard let obj = try? JSONSerialization.jsonObject(with: json) else { return [] }
        let entries: [Any]
        if let dict = obj as? [String: Any], let data = dict["data"] as? [Any] {
            entries = data
        } else if let array = obj as? [Any] {
            entries = array
        } else {
            return []
        }
        return entries.compactMap { item in
            guard let dict = item as? [String: Any], let id = dict["id"] as? String else {
                return nil
            }
            return ModelInfo(id: id, kind: kind(for: id))
        }
    }

    static func defaultChat(in models: [ModelInfo]) -> String {
        let chat = models.filter { $0.kind == .chat }
        if chat.contains(where: { $0.id == "grok-4.6" }) {
            return "grok-4.6"
        }
        return chat.first?.id ?? fallbackChat[0]
    }

    static func partition(_ models: [ModelInfo]) -> (chat: [ModelInfo], image: [ModelInfo]) {
        (models.filter { $0.kind == .chat }, models.filter { $0.kind == .image })
    }

    private static func kind(for id: String) -> ModelInfo.Kind {
        if id.contains("imagine-image") { return .image }
        if id.contains("imagine-video") { return .other }
        return .chat
    }
}
