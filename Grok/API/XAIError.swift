import Foundation

enum XAIError: Error, Equatable, Sendable {
    case unauthorized
    case notEntitled
    case rateLimited(retryAfter: TimeInterval?)
    case server(status: Int, message: String)
    case transport(String)
    case emptyCatalog
}
