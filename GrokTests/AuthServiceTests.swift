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
        #expect(try store.get("oauth.userinfo") == nil)
    }

    @MainActor
    @Test func forceRefreshRefreshesUnexpiredToken() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        var refreshCount = 0
        http.onRequest = { req in
            if req.url == OAuthConfig.tokenEndpoint {
                refreshCount += 1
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
            expiresAt: now.addingTimeInterval(3600),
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
        #expect(try await service.accessToken() == "old")
        #expect(refreshCount == 0)
        #expect(try await service.accessToken(forceRefresh: true) == "new")
        #expect(refreshCount == 1)
    }

    @MainActor
    @Test func credentialKindSwitchDeletesTheOtherSecret() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { req in
            if req.url == OAuthConfig.userInfoEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"email":"ada@example.com","name":"Ada"}"#.utf8)
                )
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http, clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        try await service.signInWithAPIKey("xai-first")
        #expect(try store.get("apiKey") != nil)

        let tokens = TokenSet(
            accessToken: "access",
            refreshToken: "refresh",
            expiresAt: now.addingTimeInterval(3600),
            tokenType: "Bearer",
            scopes: nil
        )
        try await service.completeOAuth(tokens: tokens)
        #expect(service.activeKind == .oauth)
        #expect(try store.get("apiKey") == nil)
        #expect(try store.get("oauth.tokens") != nil)
        #expect(service.userEmail == "ada@example.com")
        #expect(try store.get("oauth.userinfo") != nil)

        try await service.signInWithAPIKey("xai-second")
        #expect(service.activeKind == .apiKey)
        #expect(try store.get("apiKey") != nil)
        #expect(try store.get("oauth.tokens") == nil)
        #expect(try store.get("oauth.userinfo") == nil)
        #expect(service.userEmail == nil)
        #expect(service.userName == nil)
    }

    @MainActor
    @Test func oauthUserInfoSurvivesRelaunch() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { req in
            if req.url == OAuthConfig.userInfoEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"email":"ada@example.com","name":"Ada"}"#.utf8)
                )
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http, clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        try await service.completeOAuth(
            tokens: TokenSet(
                accessToken: "access",
                refreshToken: "refresh",
                expiresAt: now.addingTimeInterval(3600),
                tokenType: "Bearer",
                scopes: nil
            )
        )
        #expect(service.userEmail == "ada@example.com")
        #expect(service.userName == "Ada")

        let relaunched = AuthService(
            store: store,
            oauth: OAuthClient(http: MockHTTP(), clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        #expect(relaunched.isAuthenticated)
        #expect(relaunched.activeKind == .oauth)
        #expect(relaunched.userEmail == "ada@example.com")
        #expect(relaunched.userName == "Ada")

        await relaunched.refreshProfile()
        #expect(relaunched.userEmail == "ada@example.com")
        #expect(relaunched.userName == "Ada")
    }
}
