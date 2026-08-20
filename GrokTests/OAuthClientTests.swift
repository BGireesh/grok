import Testing
import Foundation
@testable import Grok

enum MockStreamBehavior: Sendable {
    case chunks([Data])
    case statusError(HTTPStatusError)
    case hang([Data])
}

final class MockHTTP: HTTPPerforming, @unchecked Sendable {
    var onRequest: (HTTPRequest) -> HTTPResponse = { _ in
        HTTPResponse(status: 500, headers: [:], body: Data())
    }
    var streamChunks: [Data] = []
    var streamError: HTTPStatusError?
    var hangStream = false
    var streamCalls: [HTTPRequest] = []
    var onStream: ((HTTPRequest) -> Void)?
    var streamBehaviors: [MockStreamBehavior] = []

    func perform(_ request: HTTPRequest) async throws -> HTTPResponse {
        onRequest(request)
    }

    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<Data, Error> {
        streamCalls.append(request)
        onStream?(request)
        if !streamBehaviors.isEmpty {
            return makeStream(streamBehaviors.removeFirst())
        }
        if hangStream {
            return makeStream(.hang(streamChunks))
        }
        if let streamError {
            return makeStream(.statusError(streamError))
        }
        return makeStream(.chunks(streamChunks))
    }

    private func makeStream(_ behavior: MockStreamBehavior) -> AsyncThrowingStream<Data, Error> {
        switch behavior {
        case .chunks(let chunks):
            return AsyncThrowingStream { continuation in
                for chunk in chunks {
                    continuation.yield(chunk)
                }
                continuation.finish()
            }
        case .statusError(let error):
            return AsyncThrowingStream { continuation in
                continuation.finish(throwing: error)
            }
        case .hang(let chunks):
            return AsyncThrowingStream { continuation in
                let task = Task {
                    do {
                        for chunk in chunks {
                            try Task.checkCancellation()
                            continuation.yield(chunk)
                        }
                        while !Task.isCancelled {
                            try await Task.sleep(nanoseconds: 20_000_000)
                        }
                        continuation.finish()
                    } catch {
                        continuation.finish()
                    }
                }
                continuation.onTermination = { _ in task.cancel() }
            }
        }
    }
}

struct OAuthClientTests {
    @Test func exchangeCodeEncodesFormFields() async throws {
        let http = MockHTTP()
        let captured = RequestBox()
        http.onRequest = { req in
            captured.request = req
            return HTTPResponse(
                status: 200,
                headers: [:],
                body: Data(#"{"access_token":"a","refresh_token":"r","expires_in":120,"token_type":"Bearer","scope":"openid"}"#.utf8)
            )
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let client = OAuthClient(http: http, clock: FixedClock(date: now))
        let redirect = URL(string: "http://127.0.0.1:9/callback")!
        let tokens = try await client.exchangeCode("the-code", redirectURI: redirect, verifier: "ver")
        #expect(tokens.accessToken == "a")
        #expect(tokens.refreshToken == "r")
        #expect(tokens.expiresAt == now.addingTimeInterval(120))
        #expect(tokens.tokenType == "Bearer")
        #expect(tokens.scopes == "openid")

        let req = try #require(captured.request)
        #expect(req.method == "POST")
        #expect(req.url == OAuthConfig.tokenEndpoint)
        #expect(req.headers["Content-Type"] == "application/x-www-form-urlencoded")
        let fields = formFields(req.body)
        #expect(fields["grant_type"] == "authorization_code")
        #expect(fields["code"] == "the-code")
        #expect(fields["redirect_uri"] == redirect.absoluteString)
        #expect(fields["code_verifier"] == "ver")
        #expect(fields["client_id"] == OAuthConfig.clientID)
    }

    @Test func refreshUsesRefreshTokenGrant() async throws {
        let http = MockHTTP()
        let captured = RequestBox()
        http.onRequest = { req in
            captured.request = req
            return HTTPResponse(
                status: 200,
                headers: [:],
                body: Data(#"{"access_token":"n","token_type":"Bearer"}"#.utf8)
            )
        }
        let now = Date(timeIntervalSince1970: 2_000_000)
        let client = OAuthClient(http: http, clock: FixedClock(date: now))
        let tokens = try await client.refresh("r1")
        #expect(tokens.accessToken == "n")
        #expect(tokens.expiresAt == now.addingTimeInterval(3600))

        let req = try #require(captured.request)
        #expect(req.method == "POST")
        #expect(req.url == OAuthConfig.tokenEndpoint)
        let fields = formFields(req.body)
        #expect(fields["grant_type"] == "refresh_token")
        #expect(fields["refresh_token"] == "r1")
        #expect(fields["client_id"] == OAuthConfig.clientID)
    }

    @Test func invalidGrantMapsToSignedOut() async {
        let http = MockHTTP()
        http.onRequest = { _ in
            HTTPResponse(
                status: 400,
                headers: [:],
                body: Data(#"{"error":"invalid_grant"}"#.utf8)
            )
        }
        let client = OAuthClient(http: http)
        await #expect(throws: AuthError.signedOut) {
            _ = try await client.refresh("r1")
        }
    }

    @Test func exchangeCodeInvalidGrantMapsToSignedOut() async {
        let http = MockHTTP()
        http.onRequest = { _ in
            HTTPResponse(
                status: 401,
                headers: [:],
                body: Data(#"{"error":"invalid_grant"}"#.utf8)
            )
        }
        let client = OAuthClient(http: http)
        await #expect(throws: AuthError.signedOut) {
            _ = try await client.exchangeCode(
                "x",
                redirectURI: URL(string: "http://127.0.0.1/callback")!,
                verifier: "v"
            )
        }
    }

    @Test func userInfoParsesEmailAndName() async throws {
        let http = MockHTTP()
        let captured = RequestBox()
        http.onRequest = { req in
            captured.request = req
            return HTTPResponse(
                status: 200,
                headers: [:],
                body: Data(#"{"email":"a@b.c","name":"Ada"}"#.utf8)
            )
        }
        let info = try await OAuthClient(http: http).userInfo(accessToken: "tok")
        #expect(info.email == "a@b.c")
        #expect(info.name == "Ada")
        let req = try #require(captured.request)
        #expect(req.method == "GET")
        #expect(req.url == OAuthConfig.userInfoEndpoint)
        #expect(req.headers["Authorization"] == "Bearer tok")
    }

    @Test func requestDeviceCodeParsesPayload() async throws {
        let http = MockHTTP()
        let captured = RequestBox()
        http.onRequest = { req in
            captured.request = req
            return HTTPResponse(
                status: 200,
                headers: [:],
                body: Data(#"{"device_code":"dc","user_code":"WDJB-MJHT","verification_uri":"https://accounts.x.ai/oauth2/device","interval":5,"expires_in":1800}"#.utf8)
            )
        }
        let device = try await OAuthClient(http: http).requestDeviceCode(scopes: OAuthConfig.scopes)
        #expect(device.deviceCode == "dc")
        #expect(device.userCode == "WDJB-MJHT")
        #expect(device.verificationURL.absoluteString == "https://accounts.x.ai/oauth2/device")
        #expect(device.interval == 5)
        #expect(device.expiresIn == 1800)
        let fields = formFields(try #require(captured.request).body)
        #expect(fields["grant_type"] == nil || fields["client_id"] == OAuthConfig.clientID)
        #expect(fields["client_id"] == OAuthConfig.clientID)
        #expect(fields["scope"] == OAuthConfig.scopes)
    }

    @Test func pollDeviceReturnsNilWhenPending() async throws {
        let http = MockHTTP()
        let captured = RequestBox()
        http.onRequest = { req in
            captured.request = req
            return HTTPResponse(
                status: 400,
                headers: [:],
                body: Data(#"{"error":"authorization_pending"}"#.utf8)
            )
        }
        let tokens = try await OAuthClient(http: http).pollDevice(deviceCode: "dc")
        #expect(tokens == nil)
        let fields = formFields(try #require(captured.request).body)
        #expect(fields["grant_type"] == "urn:ietf:params:oauth:grant-type:device_code")
        #expect(fields["device_code"] == "dc")
        #expect(fields["client_id"] == OAuthConfig.clientID)
    }

    @Test func revokeDoesNotThrowOnHTTPError() async {
        let http = MockHTTP()
        http.onRequest = { _ in HTTPResponse(status: 500, headers: [:], body: Data()) }
        await OAuthClient(http: http).revoke(token: "r1")
    }
}

private final class RequestBox: @unchecked Sendable {
    var request: HTTPRequest?
}

private func formFields(_ body: Data?) -> [String: String] {
    guard let body, let raw = String(data: body, encoding: .utf8) else { return [:] }
    var result: [String: String] = [:]
    for pair in raw.split(separator: "&") {
        let parts = pair.split(separator: "=", maxSplits: 1, omittingEmptySubsequences: false)
        guard parts.count == 2 else { continue }
        let name = String(parts[0]).removingPercentEncoding ?? String(parts[0])
        let value = String(parts[1]).replacingOccurrences(of: "+", with: " ").removingPercentEncoding
            ?? String(parts[1])
        result[name] = value
    }
    return result
}
