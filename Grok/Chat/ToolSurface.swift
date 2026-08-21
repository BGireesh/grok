import Foundation

protocol ToolSurface: Sendable {
    var tools: [ToolDefinition] { get }
    func call(_ name: String, arguments: Data) async throws -> Data
}

struct ToolDefinition: Sendable, Equatable {
    var name: String
    var description: String
    var jsonSchema: Data
}

@MainActor
protocol ToolProviding: AnyObject {
    func definitions() -> [ToolDefinition]
    func call(_ name: String, arguments: Data) async throws -> Data
}

@MainActor
final class EmptyToolProvider: ToolProviding {
    func definitions() -> [ToolDefinition] { [] }

    func call(_ name: String, arguments: Data) async throws -> Data {
        throw ToolProviderError.unknownTool(name)
    }
}

@MainActor
final class ArrayToolProvider: ToolProviding {
    private let surfaces: [any ToolSurface]

    init(_ surfaces: [any ToolSurface]) {
        self.surfaces = surfaces
    }

    func definitions() -> [ToolDefinition] {
        surfaces.flatMap(\.tools)
    }

    func call(_ name: String, arguments: Data) async throws -> Data {
        for surface in surfaces where surface.tools.contains(where: { $0.name == name }) {
            return try await surface.call(name, arguments: arguments)
        }
        throw ToolProviderError.unknownTool(name)
    }
}

enum ToolProviderError: Error, Equatable {
    case unknownTool(String)
}
