import Foundation

struct XAIClient: Sendable {
    var http: any HTTPPerforming
    var baseURL: URL

    init(http: any HTTPPerforming, baseURL: URL = URL(string: "https://api.x.ai/v1")!) {
        self.http = http
        self.baseURL = baseURL
    }

    func models(bearer: String) async throws -> [ModelInfo] {
        let response = try await perform(
            HTTPRequest(
                method: "GET",
                url: baseURL.appending(path: "models"),
                headers: [
                    "Authorization": "Bearer \(bearer)",
                    "Accept": "application/json",
                ],
                body: nil
            )
        )
        try throwIfNeeded(response)
        return ModelCatalog.parse(json: response.body)
    }

    func streamResponses(bearer: String, body: Data) -> AsyncThrowingStream<Data, Error> {
        let request = HTTPRequest(
            method: "POST",
            url: baseURL.appending(path: "responses"),
            headers: [
                "Authorization": "Bearer \(bearer)",
                "Content-Type": "application/json",
                "Accept": "text/event-stream",
            ],
            body: body
        )
        let upstream = http.stream(request)
        return AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    for try await chunk in upstream {
                        try Task.checkCancellation()
                        continuation.yield(chunk)
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch let error as HTTPStatusError {
                    continuation.finish(throwing: mapStatusError(error))
                } catch let error as XAIError {
                    continuation.finish(throwing: error)
                } catch {
                    continuation.finish(throwing: XAIError.transport(error.localizedDescription))
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    func generateImages(bearer: String, body: Data) async throws -> Data {
        let response = try await perform(
            HTTPRequest(
                method: "POST",
                url: baseURL.appending(path: "images/generations"),
                headers: [
                    "Authorization": "Bearer \(bearer)",
                    "Content-Type": "application/json",
                    "Accept": "application/json",
                ],
                body: body
            )
        )
        try throwIfNeeded(response)
        return response.body
    }

    func download(_ url: URL) async throws -> Data {
        let response = try await perform(
            HTTPRequest(
                method: "GET",
                url: url,
                headers: ["Accept": "*/*"],
                body: nil
            )
        )
        try throwIfNeeded(response)
        return response.body
    }

    private func perform(_ request: HTTPRequest) async throws -> HTTPResponse {
        do {
            return try await http.perform(request)
        } catch let error as XAIError {
            throw error
        } catch let error as HTTPStatusError {
            throw mapStatusError(error)
        } catch {
            throw XAIError.transport(error.localizedDescription)
        }
    }

    private func throwIfNeeded(_ response: HTTPResponse) throws {
        if (200..<300).contains(response.status) { return }
        throw mapStatus(response.status, headers: response.headers, body: response.body)
    }

    private func mapStatusError(_ error: HTTPStatusError) -> XAIError {
        mapStatus(error.status, headers: error.headers, body: error.body)
    }

    private func mapStatus(_ status: Int, headers: [String: String], body: Data) -> XAIError {
        switch status {
        case 401:
            return .unauthorized
        case 403:
            return .notEntitled
        case 429:
            return .rateLimited(retryAfter: Self.retryAfter(in: headers))
        default:
            return .server(status: status, message: Self.serverMessage(in: body, status: status))
        }
    }

    private static func retryAfter(in headers: [String: String]) -> TimeInterval? {
        guard let raw = headers.first(where: { $0.key.caseInsensitiveCompare("Retry-After") == .orderedSame })?.value
        else { return nil }
        if let seconds = TimeInterval(raw) {
            return seconds
        }
        return nil
    }

    private static func serverMessage(in body: Data, status: Int) -> String {
        guard
            let obj = try? JSONSerialization.jsonObject(with: body) as? [String: Any]
        else {
            return "HTTP \(status)"
        }
        if let message = obj["message"] as? String {
            return message
        }
        if let error = obj["error"] as? String {
            return error
        }
        if let error = obj["error"] as? [String: Any], let message = error["message"] as? String {
            return message
        }
        return "HTTP \(status)"
    }
}
