import Foundation

struct HTTPRequest: Sendable {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: Data?
}

struct HTTPResponse: Sendable {
    var status: Int
    var headers: [String: String]
    var body: Data
}

struct HTTPStatusError: Error, Equatable, Sendable {
    var status: Int
    var headers: [String: String]
    var body: Data
}

protocol HTTPPerforming: Sendable {
    func perform(_ request: HTTPRequest) async throws -> HTTPResponse
    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<Data, Error>
}

protocol Clock: Sendable {
    func now() -> Date
}

struct SystemClock: Clock {
    func now() -> Date { Date() }
}

struct FixedClock: Clock {
    var date: Date
    func now() -> Date { date }
}
