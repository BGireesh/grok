import Foundation

struct ConnectorCredentials: Codable, Equatable, Sendable {
    var mcpURL: String
    var accessToken: String?
    var refreshToken: String?
    var keys: [String: String]
}

struct ConnectorCredentialStore: Sendable {
    var secrets: any SecretStore

    func load(id: String) throws -> ConnectorCredentials? {
        guard let data = try secrets.get(Self.key(id)) else { return nil }
        return try JSONDecoder().decode(ConnectorCredentials.self, from: data)
    }

    func save(id: String, _ credentials: ConnectorCredentials) throws {
        try secrets.set(Self.key(id), value: JSONEncoder().encode(credentials))
    }

    func delete(id: String) throws {
        try secrets.delete(Self.key(id))
    }

    func connectedIDs(from catalog: [ConnectorDefinition] = ConnectorCatalog.all) throws -> [String] {
        catalog.compactMap { definition in
            (try? load(id: definition.id)) != nil ? definition.id : nil
        }
    }

    private static func key(_ id: String) -> String {
        "connector.\(id)"
    }
}
