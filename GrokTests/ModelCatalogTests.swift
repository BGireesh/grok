import Foundation
import Testing
@testable import Grok

struct ModelCatalogTests {
    @Test func parseSplitsChatImageAndVideoByID() throws {
        let json = Data("""
        {
          "data": [
            {"id":"grok-4.6","owned_by":"xai"},
            {"id":"grok-4.5","owned_by":"xai"},
            {"id":"grok-imagine-image","owned_by":"xai"},
            {"id":"grok-imagine-video","owned_by":"xai"},
            {"id":"grok-imagine-image-2.0","owned_by":"xai"}
          ]
        }
        """.utf8)
        let models = ModelCatalog.parse(json: json)
        #expect(models == [
            ModelInfo(id: "grok-4.6", kind: .chat),
            ModelInfo(id: "grok-4.5", kind: .chat),
            ModelInfo(id: "grok-imagine-image", kind: .image),
            ModelInfo(id: "grok-imagine-video", kind: .other),
            ModelInfo(id: "grok-imagine-image-2.0", kind: .image),
        ])
    }

    @Test func parseSkipsEntriesWithoutIDAndMalformedJSON() {
        let missing = Data(#"{"data":[{"owned_by":"xai"},{"id":"grok-4.3","owned_by":"xai"}]}"#.utf8)
        #expect(ModelCatalog.parse(json: missing) == [ModelInfo(id: "grok-4.3", kind: .chat)])
        #expect(ModelCatalog.parse(json: Data("not-json".utf8)) == [])
        #expect(ModelCatalog.parse(json: Data("{}".utf8)) == [])
    }

    @Test func parseAcceptsBareArray() {
        let json = Data(#"[{"id":"grok-4.3","owned_by":"xai"}]"#.utf8)
        #expect(ModelCatalog.parse(json: json) == [ModelInfo(id: "grok-4.3", kind: .chat)])
    }

    @Test func defaultChatPrefersGrok46ThenFirstChatThenFallback() {
        let mixed = [
            ModelInfo(id: "grok-imagine-image", kind: .image),
            ModelInfo(id: "grok-4.5", kind: .chat),
            ModelInfo(id: "grok-4.6", kind: .chat),
        ]
        #expect(ModelCatalog.defaultChat(in: mixed) == "grok-4.6")

        let without46 = [
            ModelInfo(id: "grok-imagine-image", kind: .image),
            ModelInfo(id: "grok-4.5", kind: .chat),
        ]
        #expect(ModelCatalog.defaultChat(in: without46) == "grok-4.5")

        #expect(ModelCatalog.defaultChat(in: []) == "grok-4.6")
        #expect(ModelCatalog.defaultChat(in: [ModelInfo(id: "grok-imagine-image", kind: .image)]) == "grok-4.6")
    }

    @Test func partitionDropsOther() {
        let models = [
            ModelInfo(id: "grok-4.6", kind: .chat),
            ModelInfo(id: "grok-imagine-image", kind: .image),
            ModelInfo(id: "grok-imagine-video", kind: .other),
        ]
        let parts = ModelCatalog.partition(models)
        #expect(parts.chat == [ModelInfo(id: "grok-4.6", kind: .chat)])
        #expect(parts.image == [ModelInfo(id: "grok-imagine-image", kind: .image)])
    }

    @Test func fallbacksMatchSpec() {
        #expect(ModelCatalog.fallbackChat == ["grok-4.6", "grok-4.5", "grok-4.3", "grok-build-0.1"])
        #expect(ModelCatalog.fallbackImagine == "grok-imagine-image")
    }
}
