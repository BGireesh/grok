import Foundation

struct MCPTool: Equatable, Sendable {
    var name: String
    var description: String
    var jsonSchema: Data
}

struct MCPClient: Sendable {
    var http: any HTTPPerforming
    var endpoint: URL
    var headers: [String: String]
    var sessionID: String?

    func initialize() async throws {
        let params: [String: Any] = [
            "protocolVersion": "2025-03-26",
            "capabilities": ["tools": [String: Any]()],
            "clientInfo": [
                "name": AppIdentity.displayName,
                "version": "0.1.0",
            ],
        ]
        _ = try await rpc(method: "initialize", params: params)
        let notify = try MCPJSONRPC.notification(method: "notifications/initialized")
        _ = try await post(notify, expectJSON: false)
    }

    func listTools() async throws -> [MCPTool] {
        let result = try await rpc(method: "tools/list", params: [:])
        let obj = result as? [String: Any]
        let raw = (obj?["tools"] as? [Any]) ?? (result as? [Any]) ?? []
        return raw.compactMap { item in
            guard
                let dict = item as? [String: Any],
                let name = dict["name"] as? String
            else { return nil }
            let description = dict["description"] as? String ?? name
            let schemaObject = dict["inputSchema"] ?? dict["input_schema"] ?? ["type": "object"]
            let schema = (try? JSONSerialization.data(withJSONObject: schemaObject)) ?? Data(#"{}"#.utf8)
            return MCPTool(name: name, description: description, jsonSchema: schema)
        }
    }

    func call(name: String, arguments: Data) async throws -> Data {
        let parsed = (try? JSONSerialization.jsonObject(with: arguments)) ?? [String: Any]()
        let result = try await rpc(
            method: "tools/call",
            params: [
                "name": name,
                "arguments": parsed,
            ]
        )
        if let data = try? JSONSerialization.data(withJSONObject: result, options: [.prettyPrinted]) {
            return data
        }
        if let text = result as? String {
            return Data(text.utf8)
        }
        return Data(String(describing: result).utf8)
    }

    private func rpc(method: String, params: [String: Any]?) async throws -> Any {
        let body = try MCPJSONRPC.request(id: Int(Date().timeIntervalSince1970 * 1000) % 1_000_000, method: method, params: params)
        let data = try await post(body, expectJSON: true)
        return try MCPJSONRPC.parseResult(data)
    }

    private func post(_ body: Data, expectJSON: Bool) async throws -> Data {
        var requestHeaders = headers
        requestHeaders["Content-Type"] = "application/json"
        requestHeaders["Accept"] = "application/json, text/event-stream"
        if let sessionID {
            requestHeaders["Mcp-Session-Id"] = sessionID
        }
        let response = try await http.perform(
            HTTPRequest(method: "POST", url: endpoint, headers: requestHeaders, body: body)
        )
        if response.status == 401 {
            throw MCPClientError.unauthorized
        }
        if response.status >= 400 {
            throw MCPClientError.server("HTTP \(response.status)")
        }
        if let sid = response.headers.first(where: { $0.key.lowercased() == "mcp-session-id" })?.value {
            // session is value-type; caller should copy
            _ = sid
        }
        if expectJSON {
            return extractJSON(from: response.body)
        }
        return response.body
    }

    private func extractJSON(from body: Data) -> Data {
        guard let text = String(data: body, encoding: .utf8) else { return body }
        if text.contains("data:") {
            var payloads: [String] = []
            for line in text.split(separator: "\n") where line.hasPrefix("data:") {
                var value = line.dropFirst(5)
                if value.first == " " { value = value.dropFirst() }
                payloads.append(String(value))
            }
            if let last = payloads.last, !last.isEmpty {
                return Data(last.utf8)
            }
        }
        return body
    }
}

enum MCPHeaders {
    static func make(definition: ConnectorDefinition, credentials: ConnectorCredentials) -> [String: String] {
        var headers: [String: String] = [:]
        if let token = credentials.accessToken, !token.isEmpty {
            headers["Authorization"] = token.hasPrefix("Bearer ") ? token : "Bearer \(token)"
        }
        for field in definition.fields {
            guard let header = field.header, let value = credentials.keys[field.key], !value.isEmpty else {
                continue
            }
            if header == "Authorization", !value.hasPrefix("Bearer ") {
                headers[header] = "Bearer \(value)"
            } else {
                headers[header] = value
            }
        }
        return headers
    }
}
