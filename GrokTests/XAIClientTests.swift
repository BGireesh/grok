import Foundation
import Testing
@testable import Grok

struct XAIClientTests {
    @Test func modelsGetMapsCatalogAndBearer() async throws {
        let http = APIMockHTTP()
        http.performResult = HTTPResponse(
            status: 200,
            headers: [:],
            body: Data(#"{"data":[{"id":"grok-4.6","owned_by":"xai"},{"id":"grok-imagine-image","owned_by":"xai"}]}"#.utf8)
        )
        let client = XAIClient(http: http)
        let models = try await client.models(bearer: "tok")
        #expect(models == [
            ModelInfo(id: "grok-4.6", kind: .chat),
            ModelInfo(id: "grok-imagine-image", kind: .image),
        ])
        let req = try #require(http.lastRequest)
        #expect(req.method == "GET")
        #expect(req.url.absoluteString == "https://api.x.ai/v1/models")
        #expect(req.headers["Authorization"] == "Bearer tok")
        #expect(req.headers["Accept"] == "application/json")
        #expect(req.body == nil)
    }

    @Test func modelsEmptyListReturnsEmptyNotError() async throws {
        let http = APIMockHTTP()
        http.performResult = HTTPResponse(status: 200, headers: [:], body: Data(#"{"data":[]}"#.utf8))
        let models = try await XAIClient(http: http).models(bearer: "tok")
        #expect(models == [])
    }

    @Test func modelsUnauthorizedAndForbidden() async {
        let http = APIMockHTTP()
        http.performResult = HTTPResponse(status: 401, headers: [:], body: Data())
        await #expect(throws: XAIError.unauthorized) {
            _ = try await XAIClient(http: http).models(bearer: "tok")
        }
        http.performResult = HTTPResponse(status: 403, headers: [:], body: Data())
        await #expect(throws: XAIError.notEntitled) {
            _ = try await XAIClient(http: http).models(bearer: "tok")
        }
    }

    @Test func modelsRateLimitedReadsRetryAfter() async {
        let http = APIMockHTTP()
        http.performResult = HTTPResponse(
            status: 429,
            headers: ["Retry-After": "12"],
            body: Data()
        )
        do {
            _ = try await XAIClient(http: http).models(bearer: "tok")
            Issue.record("expected rateLimited")
        } catch let error as XAIError {
            #expect(error == .rateLimited(retryAfter: 12))
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func modelsServerErrorIncludesMessage() async {
        let http = APIMockHTTP()
        http.performResult = HTTPResponse(
            status: 500,
            headers: [:],
            body: Data(#"{"error":{"message":"nope"}}"#.utf8)
        )
        do {
            _ = try await XAIClient(http: http).models(bearer: "tok")
            Issue.record("expected server")
        } catch let error as XAIError {
            #expect(error == .server(status: 500, message: "nope"))
        } catch {
            Issue.record("unexpected \(error)")
        }
    }

    @Test func streamResponsesPostsBodyToResponses() async throws {
        let http = APIMockHTTP()
        http.streamChunks = [Data("chunk".utf8)]
        let body = Data(#"{"model":"grok-4.6"}"#.utf8)
        let client = XAIClient(http: http)
        var chunks: [Data] = []
        for try await chunk in client.streamResponses(bearer: "tok", body: body) {
            chunks.append(chunk)
        }
        #expect(chunks == [Data("chunk".utf8)])
        let req = try #require(http.lastRequest)
        #expect(req.method == "POST")
        #expect(req.url.absoluteString == "https://api.x.ai/v1/responses")
        #expect(req.headers["Authorization"] == "Bearer tok")
        #expect(req.headers["Content-Type"] == "application/json")
        #expect(req.headers["Accept"] == "text/event-stream")
        #expect(req.body == body)
    }

    @Test func streamResponsesMapsHTTPStatusError() async {
        let http = APIMockHTTP()
        http.streamError = HTTPStatusError(status: 401, headers: [:], body: Data())
        await #expect(throws: XAIError.unauthorized) {
            for try await _ in XAIClient(http: http).streamResponses(bearer: "tok", body: Data()) {}
        }
        http.streamError = HTTPStatusError(status: 403, headers: [:], body: Data())
        await #expect(throws: XAIError.notEntitled) {
            for try await _ in XAIClient(http: http).streamResponses(bearer: "tok", body: Data()) {}
        }
    }

    @Test func generateImagesPostsToImagineEndpoint() async throws {
        let http = APIMockHTTP()
        let payload = Data(#"{"b64":"xx"}"#.utf8)
        http.performResult = HTTPResponse(status: 200, headers: [:], body: payload)
        let body = Data(#"{"prompt":"a cat"}"#.utf8)
        let data = try await XAIClient(http: http).generateImages(bearer: "tok", body: body)
        #expect(data == payload)
        let req = try #require(http.lastRequest)
        #expect(req.method == "POST")
        #expect(req.url.absoluteString == "https://api.x.ai/v1/images/generations")
        #expect(req.headers["Authorization"] == "Bearer tok")
        #expect(req.headers["Content-Type"] == "application/json")
        #expect(req.body == body)
    }

    @Test func generateImagesMapsForbidden() async {
        let http = APIMockHTTP()
        http.performResult = HTTPResponse(status: 403, headers: [:], body: Data())
        await #expect(throws: XAIError.notEntitled) {
            _ = try await XAIClient(http: http).generateImages(bearer: "tok", body: Data())
        }
    }

    @Test func downloadGetsImageBytes() async throws {
        let http = APIMockHTTP()
        let payload = Data([0x89, 0x50, 0x4E, 0x47])
        http.performResult = HTTPResponse(status: 200, headers: [:], body: payload)
        let url = URL(string: "https://example.com/a.png")!
        let data = try await XAIClient(http: http).download(url)
        #expect(data == payload)
        let req = try #require(http.lastRequest)
        #expect(req.method == "GET")
        #expect(req.url == url)
        #expect(req.body == nil)
    }
}

private final class APIMockHTTP: HTTPPerforming, @unchecked Sendable {
    var lastRequest: HTTPRequest?
    var performResult = HTTPResponse(status: 500, headers: [:], body: Data())
    var streamChunks: [Data] = []
    var streamError: Error?

    func perform(_ request: HTTPRequest) async throws -> HTTPResponse {
        lastRequest = request
        return performResult
    }

    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<Data, Error> {
        lastRequest = request
        let chunks = streamChunks
        let error = streamError
        return AsyncThrowingStream { continuation in
            for chunk in chunks {
                continuation.yield(chunk)
            }
            if let error {
                continuation.finish(throwing: error)
            } else {
                continuation.finish()
            }
        }
    }
}
