import Testing
import Foundation
@testable import Grok

struct AuthServiceTests {
    @MainActor
    @Test func apiKeyBecomesActiveToken() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        let clock = FixedClock(date: Date(timeIntervalSince1970: 1_000_000))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http),
            clock: clock,
            modelsValidator: { key in if key == "bad" { throw AuthError.invalidAPIKey } }
        )
        try await service.signInWithAPIKey("xai-good")
        #expect(service.isAuthenticated)
        #expect(service.activeKind == .apiKey)
        #expect(try await service.accessToken() == "xai-good")
    }

    @MainActor
    @Test func badAPIKeyIsNotStored() async throws {
        let store = MemorySecretStore()
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: MockHTTP()),
            clock: FixedClock(date: Date()),
            modelsValidator: { key in if key == "bad" { throw AuthError.invalidAPIKey } }
        )
        await #expect(throws: AuthError.invalidAPIKey) {
            try await service.signInWithAPIKey("bad")
        }
        #expect(service.isAuthenticated == false)
        #expect(try store.get("apiKey") == nil)
    }

    @MainActor
    @Test func oauthAccessTokenRefreshesBeforeExpiry() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { req in
            if req.url == OAuthConfig.tokenEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"access_token":"new","refresh_token":"r2","expires_in":3600,"token_type":"Bearer"}"#.utf8)
                )
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let tokens = TokenSet(
            accessToken: "old",
            refreshToken: "r1",
            expiresAt: now.addingTimeInterval(30),
            tokenType: "Bearer",
            scopes: nil
        )
        try store.set("oauth.tokens", value: JSONEncoder().encode(tokens))
        try store.set("activeKind", value: Data("oauth".utf8))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http, clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        let token = try await service.accessToken()
        #expect(token == "new")
    }

    @MainActor
    @Test func invalidGrantSignsOut() async {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { _ in
            HTTPResponse(
                status: 400,
                headers: [:],
                body: Data(#"{"error":"invalid_grant"}"#.utf8)
            )
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let tokens = TokenSet(
            accessToken: "old",
            refreshToken: "r1",
            expiresAt: now.addingTimeInterval(10),
            tokenType: "Bearer",
            scopes: nil
        )
        try? store.set("oauth.tokens", value: JSONEncoder().encode(tokens))
        try? store.set("activeKind", value: Data("oauth".utf8))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http, clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        await #expect(throws: AuthError.signedOut) {
            _ = try await service.accessToken()
        }
        #expect(service.isAuthenticated == false)
    }

    @MainActor
    @Test func signOutClearsSecretsButDoesNotThrowIfRevokeFails() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { _ in HTTPResponse(status: 500, headers: [:], body: Data()) }
        try store.set("apiKey", value: Data("xai-z".utf8))
        try store.set("activeKind", value: Data("apiKey".utf8))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http),
            clock: FixedClock(date: Date()),
            modelsValidator: { _ in }
        )
        try await service.signInWithAPIKey("xai-z")
        await service.signOut()
        #expect(service.isAuthenticated == false)
        #expect(try store.get("apiKey") == nil)
    }
}
