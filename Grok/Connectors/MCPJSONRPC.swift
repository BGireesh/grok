import Foundation

enum MCPJSONRPC {
    static func request(id: Int, method: String, params: [String: Any]? = nil) throws -> Data {
        var body: [String: Any] = [
            "jsonrpc": "2.0",
            "id": id,
            "method": method,
        ]
        if let params {
            body["params"] = params
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    static func notification(method: String, params: [String: Any]? = nil) throws -> Data {
        var body: [String: Any] = [
            "jsonrpc": "2.0",
            "method": method,
        ]
        if let params {
            body["params"] = params
        }
        return try JSONSerialization.data(withJSONObject: body)
    }

    static func parseResult(_ data: Data) throws -> Any {
        guard
            let obj = try JSONSerialization.jsonObject(with: data) as? [String: Any]
        else {
            throw MCPClientError.invalidResponse
        }
        if let error = obj["error"] as? [String: Any] {
            let message = (error["message"] as? String) ?? "MCP error"
            throw MCPClientError.server(message)
        }
        guard let result = obj["result"] else {
            throw MCPClientError.invalidResponse
        }
        return result
    }
}

enum MCPClientError: Error, Equatable {
    case invalidResponse
    case server(String)
    case unauthorized
    case missingURL
}
