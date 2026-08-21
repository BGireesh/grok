import Foundation
import Testing
@testable import Grok

struct ConnectorCatalogTests {
    @Test func includesTheFiveLaunchConnectors() {
        let ids = ConnectorCatalog.all.map(\.id)
        #expect(ids == ["cloudflare", "hubspot", "datadog", "grafana", "metabase"])
        #expect(ConnectorCatalog.definition(id: "hubspot")?.supportsOAuth == true)
        #expect(ConnectorCatalog.definition(id: "metabase")?.supportsOAuth == false)
    }
}

struct ConnectorCredentialStoreTests {
    @Test func roundTripAndDelete() throws {
        let secrets = MemorySecretStore()
        let store = ConnectorCredentialStore(secrets: secrets)
        let creds = ConnectorCredentials(
            mcpURL: "https://mcp.example.com",
            accessToken: "tok",
            refreshToken: nil,
            keys: ["apiKey": "secret"]
        )
        try store.save(id: "hubspot", creds)
        #expect(try store.load(id: "hubspot") == creds)
        #expect(try store.connectedIDs() == ["hubspot"])
        try store.delete(id: "hubspot")
        #expect(try store.load(id: "hubspot") == nil)
    }
}

struct MCPJSONRPCTests {
    @Test func requestEncodesMethodAndParsesResult() throws {
        let body = try MCPJSONRPC.request(id: 1, method: "tools/list", params: [:])
        let obj = try JSONSerialization.jsonObject(with: body) as? [String: Any]
        #expect(obj?["method"] as? String == "tools/list")
        #expect(obj?["jsonrpc"] as? String == "2.0")
        let result = try MCPJSONRPC.parseResult(Data(#"{"jsonrpc":"2.0","id":1,"result":{"tools":[]}}"#.utf8))
        let dict = try #require(result as? [String: Any])
        #expect((dict["tools"] as? [Any])?.isEmpty == true)
    }

    @Test func parseResultThrowsServerError() {
        #expect(throws: MCPClientError.server("nope")) {
            try MCPJSONRPC.parseResult(Data(#"{"error":{"message":"nope"}}"#.utf8))
        }
    }
}
