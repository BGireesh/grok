import Combine
import Foundation

@MainActor
final class AuthService: ObservableObject {
    @Published private(set) var isAuthenticated: Bool
    @Published private(set) var activeKind: AuthKind?
    @Published private(set) var userEmail: String?
    @Published private(set) var userName: String?

    private let store: any SecretStore
    private var oauth: OAuthClient
    private let clock: any Clock
    private let modelsValidator: (String) async throws -> Void

    private enum Keys {
        static let oauthTokens = "oauth.tokens"
        static let apiKey = "apiKey"
        static let activeKind = "activeKind"
        static let userInfo = "oauth.userinfo"
    }

    init(
        store: any SecretStore,
        oauth: OAuthClient,
        clock: any Clock,
        modelsValidator: @escaping (String) async throws -> Void
    ) {
        self.store = store
        self.oauth = oauth
        self.clock = clock
        self.modelsValidator = modelsValidator
        self.userEmail = nil
        self.userName = nil

        switch Self.readKind(from: store) {
        case .apiKey:
            if let data = try? store.get(Keys.apiKey), !data.isEmpty {
                activeKind = .apiKey
                isAuthenticated = true
            } else {
                activeKind = nil
                isAuthenticated = false
            }
        case .oauth:
            if Self.readTokens(from: store) != nil {
                activeKind = .oauth
                isAuthenticated = true
                if let info = Self.readUserInfo(from: store) {
                    userEmail = info.email
                    userName = info.name
                }
            } else {
                activeKind = nil
                isAuthenticated = false
            }
        case nil:
            activeKind = nil
            isAuthenticated = false
        }
    }

    func accessToken(forceRefresh: Bool = false) async throws -> String {
        switch activeKind {
        case .apiKey:
            guard let data = try store.get(Keys.apiKey),
                  let key = String(data: data, encoding: .utf8),
                  !key.isEmpty
            else {
                throw AuthError.signedOut
            }
            return key
        case .oauth:
            return try await oauthAccessToken(forceRefresh: forceRefresh)
        case nil:
            throw AuthError.signedOut
        }
    }

    func signInWithAPIKey(_ key: String) async throws {
        try await modelsValidator(key)
        try store.set(Keys.apiKey, value: Data(key.utf8))
        try store.delete(Keys.oauthTokens)
        try store.delete(Keys.userInfo)
        try store.set(Keys.activeKind, value: Data(AuthKind.apiKey.rawValue.utf8))
        activeKind = .apiKey
        isAuthenticated = true
        userEmail = nil
        userName = nil
    }

    func completeOAuth(tokens: TokenSet) async throws {
        try persistTokens(tokens)
        try store.delete(Keys.apiKey)
        try store.set(Keys.activeKind, value: Data(AuthKind.oauth.rawValue.utf8))
        activeKind = .oauth
        isAuthenticated = true
        do {
            let info = try await oauth.userInfo(accessToken: tokens.accessToken)
            applyUserInfo(info)
            try persistUserInfo(info)
        } catch {
            if let existing = Self.readUserInfo(from: store) {
                applyUserInfo(existing)
            } else {
                userEmail = nil
                userName = nil
            }
        }
    }

    func refreshProfile() async {
        guard activeKind == .oauth else { return }
        do {
            let token = try await accessToken()
            let info = try await oauth.userInfo(accessToken: token)
            applyUserInfo(info)
            try persistUserInfo(info)
        } catch {
            // Keep name/email restored from disk.
        }
    }

    func signOut() async {
        if let tokens = Self.readTokens(from: store) {
            await oauth.revoke(token: tokens.refreshToken ?? tokens.accessToken)
        }
        try? store.delete(Keys.oauthTokens)
        try? store.delete(Keys.apiKey)
        try? store.delete(Keys.activeKind)
        try? store.delete(Keys.userInfo)
        isAuthenticated = false
        activeKind = nil
        userEmail = nil
        userName = nil
    }

    private func oauthAccessToken(forceRefresh: Bool) async throws -> String {
        guard var tokens = Self.readTokens(from: store) else {
            throw AuthError.signedOut
        }
        let stale = tokens.expiresAt <= clock.now().addingTimeInterval(60)
        if forceRefresh || stale {
            guard let refreshToken = tokens.refreshToken, !refreshToken.isEmpty else {
                clearOAuthSession()
                throw AuthError.signedOut
            }
            do {
                var refreshed = try await oauth.refresh(refreshToken)
                if refreshed.refreshToken == nil {
                    refreshed.refreshToken = refreshToken
                }
                try persistTokens(refreshed)
                tokens = refreshed
            } catch AuthError.signedOut {
                clearOAuthSession()
                throw AuthError.signedOut
            }
        }
        return tokens.accessToken
    }

    private func persistTokens(_ tokens: TokenSet) throws {
        try store.set(Keys.oauthTokens, value: JSONEncoder().encode(tokens))
    }

    private func persistUserInfo(_ info: UserInfo) throws {
        try store.set(Keys.userInfo, value: JSONEncoder().encode(info))
    }

    private func applyUserInfo(_ info: UserInfo) {
        userEmail = info.email
        userName = info.name
    }

    private func clearOAuthSession() {
        try? store.delete(Keys.oauthTokens)
        try? store.delete(Keys.userInfo)
        if activeKind == .oauth {
            try? store.delete(Keys.activeKind)
            activeKind = nil
            isAuthenticated = false
            userEmail = nil
            userName = nil
        }
    }

    private static func readKind(from store: any SecretStore) -> AuthKind? {
        guard let data = try? store.get(Keys.activeKind),
              let raw = String(data: data, encoding: .utf8)
        else { return nil }
        return AuthKind(rawValue: raw)
    }

    private static func readTokens(from store: any SecretStore) -> TokenSet? {
        guard let data = try? store.get(Keys.oauthTokens) else { return nil }
        return try? JSONDecoder().decode(TokenSet.self, from: data)
    }

    private static func readUserInfo(from store: any SecretStore) -> UserInfo? {
        guard let data = try? store.get(Keys.userInfo) else { return nil }
        return try? JSONDecoder().decode(UserInfo.self, from: data)
    }
}
