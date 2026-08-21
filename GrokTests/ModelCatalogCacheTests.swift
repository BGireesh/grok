import Foundation
import Testing
@testable import Grok

struct ModelCatalogCacheTests {
    @Test func productionFileIsApplicationSupportGrokModelsJSON() {
        let expected = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Grok/models.json", isDirectory: false)
        #expect(ModelCatalogCache.applicationSupportFile == expected)
    }

    @Test func snapshotWithoutDiskUsesFallbackChatAsChatModels() async throws {
        try await withTempCache { cache, _ in
            #expect(await cache.snapshot() == fallbackChatModels)
        }
    }

    @Test func refreshParsesSavesAndReloadsFromDisk() async throws {
        try await withTempCache { cache, directory in
            let http = CatalogMockHTTP()
            http.performResult = HTTPResponse(status: 200, headers: [:], body: mixedCatalogJSON)
            let now = Date(timeIntervalSince1970: 1_000_000)

            let models = await cache.refresh(using: XAIClient(http: http), bearer: "tok", now: now)
            #expect(models == mixedCatalogModels)
            #expect(http.performCount == 1)
            #expect(http.lastRequest?.headers["Authorization"] == "Bearer tok")
            #expect(FileManager.default.fileExists(
                atPath: directory.appendingPathComponent("models.json").path
            ))

            let reloaded = ModelCatalogCache(directory: directory)
            #expect(await reloaded.snapshot() == mixedCatalogModels)
            #expect(await reloaded.snapshot() != fallbackChatModels)
        }
    }

    @Test func refreshSkipsNetworkWhenFreshAndRefetchesWhenStale() async throws {
        try await withTempCache { cache, _ in
            let http = CatalogMockHTTP()
            http.performResult = HTTPResponse(status: 200, headers: [:], body: mixedCatalogJSON)
            let t0 = Date(timeIntervalSince1970: 2_000_000)
            let client = XAIClient(http: http)

            #expect(await cache.refresh(using: client, bearer: "tok", now: t0) == mixedCatalogModels)
            #expect(http.performCount == 1)

            http.performResult = HTTPResponse(status: 200, headers: [:], body: grok45OnlyJSON)
            let atSixHours = await cache.refresh(
                using: client,
                bearer: "tok",
                now: t0.addingTimeInterval(6 * 60 * 60)
            )
            #expect(http.performCount == 1)
            #expect(atSixHours == mixedCatalogModels)

            let stale = await cache.refresh(
                using: client,
                bearer: "tok",
                now: t0.addingTimeInterval(6 * 60 * 60 + 1)
            )
            #expect(http.performCount == 2)
            #expect(stale == [ModelInfo(id: "grok-4.5", kind: .chat)])
            #expect(await cache.snapshot() == [ModelInfo(id: "grok-4.5", kind: .chat)])
        }
    }

    @Test func refreshFetchesWhenCachedModelsAreEmpty() async throws {
        try await withTempCache { cache, directory in
            let emptyEnvelope = Data(#"{"lastFetch":3000000,"data":[]}"#.utf8)
            try emptyEnvelope.write(to: directory.appendingPathComponent("models.json"))
            #expect(await cache.snapshot() == fallbackChatModels)

            let http = CatalogMockHTTP()
            http.performResult = HTTPResponse(status: 200, headers: [:], body: grok45OnlyJSON)
            let now = Date(timeIntervalSince1970: 3_000_000)
            let models = await cache.refresh(using: XAIClient(http: http), bearer: "tok", now: now)
            #expect(http.performCount == 1)
            #expect(models == [ModelInfo(id: "grok-4.5", kind: .chat)])
        }
    }

    @Test func networkThrowReturnsFallbackWhenEmptyAndLastSnapshotWhenCached() async throws {
        try await withTempCache { cache, _ in
            let http = CatalogMockHTTP()
            http.performError = XAIError.transport("down")
            let t0 = Date(timeIntervalSince1970: 4_000_000)
            let client = XAIClient(http: http)

            #expect(await cache.refresh(using: client, bearer: "tok", now: t0) == fallbackChatModels)
            #expect(http.performCount == 1)

            http.performError = nil
            http.performResult = HTTPResponse(status: 200, headers: [:], body: mixedCatalogJSON)
            #expect(await cache.refresh(using: client, bearer: "tok", now: t0) == mixedCatalogModels)

            http.performError = XAIError.transport("down")
            let staleFailure = await cache.refresh(
                using: client,
                bearer: "tok",
                now: t0.addingTimeInterval(7 * 60 * 60)
            )
            #expect(http.performCount == 3)
            #expect(staleFailure == mixedCatalogModels)
            #expect(await cache.snapshot() == mixedCatalogModels)
        }
    }

    @Test func emptyNetworkListDoesNotWipeCachedSnapshot() async throws {
        try await withTempCache { cache, _ in
            let http = CatalogMockHTTP()
            http.performResult = HTTPResponse(status: 200, headers: [:], body: mixedCatalogJSON)
            let t0 = Date(timeIntervalSince1970: 5_000_000)
            let client = XAIClient(http: http)
            #expect(await cache.refresh(using: client, bearer: "tok", now: t0) == mixedCatalogModels)

            http.performResult = HTTPResponse(status: 200, headers: [:], body: Data(#"{"data":[]}"#.utf8))
            let staleEmpty = await cache.refresh(
                using: client,
                bearer: "tok",
                now: t0.addingTimeInterval(7 * 60 * 60)
            )
            #expect(staleEmpty == mixedCatalogModels)
            #expect(await cache.snapshot() == mixedCatalogModels)
        }
    }
}

private let mixedCatalogJSON = Data("""
{
  "data": [
    {"id":"grok-4.6","owned_by":"xai"},
    {"id":"grok-imagine-image","owned_by":"xai"}
  ]
}
""".utf8)

private let grok45OnlyJSON = Data(#"{"data":[{"id":"grok-4.5","owned_by":"xai"}]}"#.utf8)

private let mixedCatalogModels = [
    ModelInfo(id: "grok-4.6", kind: .chat),
    ModelInfo(id: "grok-imagine-image", kind: .image),
]

private var fallbackChatModels: [ModelInfo] {
    ModelCatalog.fallbackChat.map { ModelInfo(id: $0, kind: .chat) }
}

private func withTempCache(_ body: (ModelCatalogCache, URL) async throws -> Void) async throws {
    let directory = FileManager.default.temporaryDirectory
        .appendingPathComponent("GrokModelCatalogCacheTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try await body(ModelCatalogCache(directory: directory), directory)
}

private final class CatalogMockHTTP: HTTPPerforming, @unchecked Sendable {
    var lastRequest: HTTPRequest?
    var performCount = 0
    var performResult = HTTPResponse(status: 500, headers: [:], body: Data())
    var performError: Error?

    func perform(_ request: HTTPRequest) async throws -> HTTPResponse {
        lastRequest = request
        performCount += 1
        if let performError {
            throw performError
        }
        return performResult
    }

    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<Data, Error> {
        lastRequest = request
        return AsyncThrowingStream { $0.finish() }
    }
}
