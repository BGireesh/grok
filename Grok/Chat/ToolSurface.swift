import Foundation

protocol ToolSurface: Sendable {
    var tools: [ToolDefinition] { get }
    func call(_ name: String, arguments: Data) async throws -> Data
}

struct ToolDefinition: Sendable {
    var name: String
    var description: String
    var jsonSchema: Data
}
