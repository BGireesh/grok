import Foundation

struct URLSessionHTTP: HTTPPerforming, @unchecked Sendable {
    var session: URLSession

    init(session: URLSession = .shared) {
        self.session = session
    }

    func perform(_ request: HTTPRequest) async throws -> HTTPResponse {
        do {
            let (data, response) = try await session.data(for: urlRequest(from: request))
            guard let http = response as? HTTPURLResponse else {
                throw AuthError.transport("invalid response")
            }
            return HTTPResponse(status: http.statusCode, headers: stringHeaders(http), body: data)
        } catch let error as AuthError {
            throw error
        } catch {
            throw AuthError.transport(error.localizedDescription)
        }
    }

    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<Data, Error> {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    let (bytes, response) = try await session.bytes(for: urlRequest(from: request))
                    guard let http = response as? HTTPURLResponse else {
                        throw AuthError.transport("invalid response")
                    }
                    if !(200..<300).contains(http.statusCode) {
                        var body = Data()
                        for try await byte in bytes {
                            body.append(byte)
                        }
                        throw HTTPStatusError(
                            status: http.statusCode,
                            headers: stringHeaders(http),
                            body: body
                        )
                    }
                    var buffer = Data()
                    buffer.reserveCapacity(4096)
                    for try await byte in bytes {
                        try Task.checkCancellation()
                        buffer.append(byte)
                        if buffer.count >= 4096 {
                            continuation.yield(buffer)
                            buffer.removeAll(keepingCapacity: true)
                        }
                    }
                    if !buffer.isEmpty {
                        continuation.yield(buffer)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as HTTPStatusError {
                    continuation.finish(throwing: error)
                } catch let error as AuthError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: AuthError.transport(error.localizedDescription))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func urlRequest(from request: HTTPRequest) -> URLRequest {
        var urlRequest = URLRequest(url: request.url)
        urlRequest.httpMethod = request.method
        urlRequest.httpBody = request.body
        for (key, value) in request.headers {
            urlRequest.setValue(value, forHTTPHeaderField: key)
        }
        return urlRequest
    }

    private func stringHeaders(_ http: HTTPURLResponse) -> [String: String] {
        var headers: [String: String] = [:]
        for (key, value) in http.allHeaderFields {
            if let key = key as? String, let value = value as? String {
                headers[key] = value
            }
        }
        return headers
    }
}
