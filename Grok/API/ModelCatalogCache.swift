import Foundation

actor ModelCatalogCache {
    nonisolated static var applicationSupportDirectory: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Grok", isDirectory: true)
    }

    nonisolated static var applicationSupportFile: URL {
        applicationSupportDirectory.appendingPathComponent("models.json")
    }

    private static let staleAfter: TimeInterval = 6 * 60 * 60

    private let fileURL: URL
    private var memory: (lastFetch: Date, models: [ModelInfo])?

    init(directory: URL = ModelCatalogCache.applicationSupportDirectory) {
        self.fileURL = directory.appendingPathComponent("models.json")
    }

    func refresh(using client: XAIClient, bearer: String, now: Date) async -> [ModelInfo] {
        if let current = currentCatalog(), now.timeIntervalSince(current.lastFetch) <= Self.staleAfter {
            return current.models
        }
        do {
            let fetched = try await client.models(bearer: bearer)
            guard !fetched.isEmpty else { return snapshot() }
            persist(fetched, lastFetch: now)
            return fetched
        } catch {
            return snapshot()
        }
    }

    func snapshot() -> [ModelInfo] {
        currentCatalog()?.models ?? Self.fallbackChatModels
    }

    private func currentCatalog() -> (lastFetch: Date, models: [ModelInfo])? {
        if let memory, !memory.models.isEmpty {
            return memory
        }
        if let disk = readDisk(), !disk.models.isEmpty {
            memory = disk
            return disk
        }
        return nil
    }

    private func readDisk() -> (lastFetch: Date, models: [ModelInfo])? {
        guard let data = try? Data(contentsOf: fileURL),
              let envelope = try? JSONDecoder().decode(Envelope.self, from: data)
        else {
            return nil
        }
        let payload = (try? JSONEncoder().encode(envelope.data)) ?? Data()
        let models = ModelCatalog.parse(json: payload)
        return (Date(timeIntervalSince1970: envelope.lastFetch), models)
    }

    private func persist(_ models: [ModelInfo], lastFetch: Date) {
        memory = (lastFetch, models)
        let envelope = Envelope(
            lastFetch: lastFetch.timeIntervalSince1970,
            data: models.map { Envelope.Entry(id: $0.id) }
        )
        guard let data = try? JSONEncoder().encode(envelope) else { return }
        let directory = fileURL.deletingLastPathComponent()
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    private static var fallbackChatModels: [ModelInfo] {
        ModelCatalog.fallbackChat.map { ModelInfo(id: $0, kind: .chat) }
    }
}

private struct Envelope: Codable {
    var lastFetch: TimeInterval
    var data: [Entry]

    struct Entry: Codable {
        var id: String
    }
}
