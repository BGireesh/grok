import Foundation
import Testing
@testable import Grok

/// Launch must not block on the Keychain. These pin the deferred-restore
/// contract: nothing is read until `restore()` is awaited.
struct AuthRestoreTests {
    private func seedAPIKey(_ store: MemorySecretStore) throws {
        try store.set("activeKind", value: Data(AuthKind.apiKey.rawValue.utf8))
        try store.set("apiKey", value: Data("xai-stored".utf8))
    }

    private func seedOAuth(_ store: MemorySecretStore, now: Date) throws {
        try store.set("activeKind", value: Data(AuthKind.oauth.rawValue.utf8))
        let tokens = TokenSet(
            accessToken: "at",
            refreshToken: "rt",
            expiresAt: now.addingTimeInterval(3600),
            tokenType: "Bearer",
            scopes: nil
        )
        try store.set("oauth.tokens", value: try JSONEncoder().encode(tokens))
    }

    @MainActor
    private func makeService(
        store: MemorySecretStore,
        restoresOnInit: Bool,
        now: Date = Date(timeIntervalSince1970: 1_000_000)
    ) -> AuthService {
        AuthService(
            store: store,
            oauth: OAuthClient(http: MockHTTP(), clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in },
            restoresOnInit: restoresOnInit
        )
    }

    @MainActor
    @Test func deferredInitReadsNothing() throws {
        let store = MemorySecretStore()
        try seedAPIKey(store)
        let service = makeService(store: store, restoresOnInit: false)
        #expect(service.isRestoring)
        #expect(service.isAuthenticated == false)
        #expect(service.activeKind == nil)
    }

    @MainActor
    @Test func restorePicksUpAPIKey() async throws {
        let store = MemorySecretStore()
        try seedAPIKey(store)
        let service = makeService(store: store, restoresOnInit: false)
        await service.restore()
        #expect(service.isRestoring == false)
        #expect(service.isAuthenticated)
        #expect(service.activeKind == .apiKey)
    }

    @MainActor
    @Test func restorePicksUpOAuthTokensAndProfile() async throws {
        let now = Date(timeIntervalSince1970: 1_000_000)
        let store = MemorySecretStore()
        try seedOAuth(store, now: now)
        try store.set(
            "oauth.userinfo",
            value: try JSONSerialization.data(withJSONObject: ["email": "a@b.c", "name": "Ada"])
        )
        let service = makeService(store: store, restoresOnInit: false, now: now)
        await service.restore()
        #expect(service.isAuthenticated)
        #expect(service.activeKind == .oauth)
        #expect(service.userEmail == "a@b.c")
        #expect(service.userName == "Ada")
    }

    @MainActor
    @Test func restoreWithEmptyStoreSettlesUnauthenticated() async throws {
        let service = makeService(store: MemorySecretStore(), restoresOnInit: false)
        await service.restore()
        #expect(service.isRestoring == false)
        #expect(service.isAuthenticated == false)
        #expect(service.activeKind == nil)
    }

    @MainActor
    @Test func kindWithoutMatchingSecretIsNotAuthenticated() async throws {
        let store = MemorySecretStore()
        try store.set("activeKind", value: Data(AuthKind.apiKey.rawValue.utf8))
        let service = makeService(store: store, restoresOnInit: false)
        await service.restore()
        #expect(service.isAuthenticated == false)
        #expect(service.activeKind == nil)
    }

    @MainActor
    @Test func restoreIsIdempotent() async throws {
        let store = MemorySecretStore()
        try seedAPIKey(store)
        let service = makeService(store: store, restoresOnInit: false)
        await service.restore()
        // A second call must not re-read or flip state back.
        try store.delete("activeKind")
        await service.restore()
        #expect(service.isAuthenticated)
        #expect(service.activeKind == .apiKey)
    }

    @MainActor
    @Test func eagerInitStillRestoresSynchronously() throws {
        let store = MemorySecretStore()
        try seedAPIKey(store)
        let service = makeService(store: store, restoresOnInit: true)
        #expect(service.isRestoring == false)
        #expect(service.isAuthenticated)
        #expect(service.activeKind == .apiKey)
    }

    @MainActor
    @Test func defaultInitIsEager() throws {
        let store = MemorySecretStore()
        try seedAPIKey(store)
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: MockHTTP()),
            clock: FixedClock(date: Date()),
            modelsValidator: { _ in }
        )
        #expect(service.isRestoring == false)
        #expect(service.isAuthenticated)
    }
}
