import Foundation

enum OAuthConfig {
    static let clientID = "b1a00492-073a-47ea-816f-4c329264a828"
    static let authorizationEndpoint = URL(string: "https://auth.x.ai/oauth2/authorize")!
    static let tokenEndpoint = URL(string: "https://auth.x.ai/oauth2/token")!
    static let deviceEndpoint = URL(string: "https://auth.x.ai/oauth2/device/code")!
    static let revokeEndpoint = URL(string: "https://auth.x.ai/oauth2/revoke")!
    static let userInfoEndpoint = URL(string: "https://auth.x.ai/oauth2/userinfo")!
    static let scopes = "openid offline_access api:access grok-cli:access"
    /// Fallback when the token endpoint rejects `api:access`. Task 4 retries authorize with this set.
    static let scopesWithoutAPIAccess = "openid offline_access grok-cli:access"

    /// Scopes for the next authorize/token request. Task 4 drops `api:access` after a 400 from the token endpoint.
    static func tokenRequestScopes(includeAPIAccess: Bool) -> String {
        includeAPIAccess ? scopes : scopesWithoutAPIAccess
    }

    static func authorizeURL(
        redirectURI: URL,
        challenge: String,
        state: String,
        nonce: String,
        scopes: String = scopes
    ) -> URL {
        var components = URLComponents(url: authorizationEndpoint, resolvingAgainstBaseURL: false)!
        components.queryItems = [
            URLQueryItem(name: "response_type", value: "code"),
            URLQueryItem(name: "client_id", value: clientID),
            URLQueryItem(name: "redirect_uri", value: redirectURI.absoluteString),
            URLQueryItem(name: "scope", value: scopes),
            URLQueryItem(name: "code_challenge", value: challenge),
            URLQueryItem(name: "code_challenge_method", value: "S256"),
            URLQueryItem(name: "state", value: state),
            URLQueryItem(name: "nonce", value: nonce),
            URLQueryItem(name: "plan", value: "generic"),
        ]
        return components.url!
    }
}
