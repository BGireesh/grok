import Foundation

struct ConnectorStatus: Equatable, Identifiable {
    var id: String
    var definition: ConnectorDefinition
    var isConnected: Bool
    var toolCount: Int
    var error: String?
}

@MainActor
final class ConnectorManager: ObservableObject, ToolProviding {
    @Published private(set) var statuses: [ConnectorStatus]
    @Published var isBusy = false

    private let http: any HTTPPerforming
    private let store: ConnectorCredentialStore
    private let openURL: @Sendable (URL) -> Void
    private var toolIndex: [String: (connectorID: String, mcpName: String)] = [:]
    private var definitionsCache: [ToolDefinition] = []

    init(
        http: any HTTPPerforming,
        secrets: any SecretStore,
        openURL: @escaping @Sendable (URL) -> Void
    ) {
        self.http = http
        self.store = ConnectorCredentialStore(secrets: secrets)
        self.openURL = openURL
        self.statuses = ConnectorCatalog.all.map {
            ConnectorStatus(id: $0.id, definition: $0, isConnected: false, toolCount: 0, error: nil)
        }
        refreshStatuses()
        Task { await reloadTools() }
    }

    func definitions() -> [ToolDefinition] {
        definitionsCache
    }

    func call(_ name: String, arguments: Data) async throws -> Data {
        guard let mapping = toolIndex[name] else {
            throw ToolProviderError.unknownTool(name)
        }
        guard
            let definition = ConnectorCatalog.definition(id: mapping.connectorID),
            let credentials = try store.load(id: mapping.connectorID),
            let url = URL(string: credentials.mcpURL), !credentials.mcpURL.isEmpty
        else {
            throw MCPClientError.missingURL
        }
        var client = MCPClient(
            http: http,
            endpoint: url,
            headers: MCPHeaders.make(definition: definition, credentials: credentials),
            sessionID: nil
        )
        try await client.initialize()
        return try await client.call(name: mapping.mcpName, arguments: arguments)
    }

    func connectWithKeys(id: String, mcpURL: String, keys: [String: String]) async {
        isBusy = true
        defer { isBusy = false }
        let credentials = ConnectorCredentials(mcpURL: mcpURL, accessToken: nil, refreshToken: nil, keys: keys)
        await probeAndSave(id: id, credentials: credentials)
    }

    func connectWithOAuth(id: String, mcpURL: String, keys: [String: String]) async {
        isBusy = true
        defer { isBusy = false }
        guard let url = URL(string: mcpURL), !mcpURL.isEmpty else {
            setError(id, MCPClientError.missingURL.localizedDescription)
            return
        }
        do {
            let discovery = try await MCPOAuth.discover(http: http, mcpURL: url)
            let server = LoopbackServer()
            let redirect = try server.start()
            defer { server.cancel() }
            var clientID = AppIdentity.bundleID
            if let registration = discovery.registrationEndpoint {
                clientID = try await MCPOAuth.register(
                    http: http,
                    endpoint: registration,
                    redirectURI: redirect
                )
            }
            var entropy = [UInt8](repeating: 0, count: 48)
            entropy = entropy.map { _ in UInt8.random(in: 0...255) }
            let pkce = PKCE.generate(entropy: entropy)
            let state = UUID().uuidString
            let nonce = UUID().uuidString
            let authorize = authorizeURL(
                discovery.authorizationEndpoint,
                clientID: clientID,
                redirect: redirect,
                challenge: pkce.challenge,
                state: state,
                nonce: nonce
            )
            openURL(authorize)
            let code = try await server.waitForCode(expectedState: state, timeout: 300)
            let tokens = try await MCPOAuth.exchangeCode(
                http: http,
                tokenURL: discovery.tokenEndpoint,
                code: code,
                redirectURI: redirect,
                verifier: pkce.verifier,
                clientID: clientID
            )
            let credentials = ConnectorCredentials(
                mcpURL: mcpURL,
                accessToken: tokens.accessToken,
                refreshToken: tokens.refreshToken,
                keys: keys
            )
            await probeAndSave(id: id, credentials: credentials)
        } catch {
            setError(id, error.localizedDescription)
        }
    }

    func disconnect(id: String) {
        try? store.delete(id: id)
        refreshStatuses()
        Task { await reloadTools() }
    }

    func reloadTools() async {
        var cache: [ToolDefinition] = []
        var index: [String: (String, String)] = [:]
        var nextStatuses = statuses
        for (offset, status) in statuses.enumerated() {
            guard let credentials = try? store.load(id: status.id),
                  let url = URL(string: credentials.mcpURL),
                  !credentials.mcpURL.isEmpty
            else { continue }
            do {
                var client = MCPClient(
                    http: http,
                    endpoint: url,
                    headers: MCPHeaders.make(definition: status.definition, credentials: credentials),
                    sessionID: nil
                )
                try await client.initialize()
                let tools = try await client.listTools()
                for tool in tools {
                    let prefixed = "\(status.id)__\(tool.name)"
                    cache.append(
                        ToolDefinition(
                            name: prefixed,
                            description: "\(status.definition.name): \(tool.description)",
                            jsonSchema: tool.jsonSchema
                        )
                    )
                    index[prefixed] = (status.id, tool.name)
                }
                nextStatuses[offset].isConnected = true
                nextStatuses[offset].toolCount = tools.count
                nextStatuses[offset].error = nil
            } catch {
                nextStatuses[offset].isConnected = (try? store.load(id: status.id)) != nil
                nextStatuses[offset].error = error.localizedDescription
            }
        }
        statuses = nextStatuses
        definitionsCache = cache
        toolIndex = index
    }

    private func probeAndSave(id: String, credentials: ConnectorCredentials) async {
        do {
            try store.save(id: id, credentials)
            await reloadTools()
            if let status = statuses.first(where: { $0.id == id }), status.toolCount == 0, status.error == nil {
                setError(id, "Connected, but the server advertised no tools.")
            }
        } catch {
            setError(id, error.localizedDescription)
        }
    }

    private func refreshStatuses() {
        statuses = ConnectorCatalog.all.map { definition in
            let connected = (try? store.load(id: definition.id)) != nil
            let existing = statuses.first { $0.id == definition.id }
            return ConnectorStatus(
                id: definition.id,
                definition: definition,
                isConnected: connected,
                toolCount: existing?.toolCount ?? 0,
                error: existing?.error
            )
        }
    }

    private func setError(_ id: String, _ message: String) {
        if let index = statuses.firstIndex(where: { $0.id == id }) {
            statuses[index].error = message
        }
    }

    private func authorizeURL(
        _ endpoint: URL,
        clientID: String,
        redirect: URL,
        challenge: String,
        state: String,
        nonce: String
    ) -> URL {
        var components = URLComponents(url: endpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirect.absoluteString),
            URLQueryItem(name: "scope", value: "openid offline_access"),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
        ]
        return components.url ?? endpoint
    }
}
