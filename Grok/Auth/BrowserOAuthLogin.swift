import Foundation

struct BrowserOAuthLogin: Sendable {
    var makePKCE: @Sendable () -> PKCE
    var makeState: @Sendable () -> String
    var makeNonce: @Sendable () -> String
    var startLoopback: @Sendable () throws -> (redirectURI: URL, wait: @Sendable () async throws -> String)
    var openURL: @Sendable (URL) -> Void
    var oauth: OAuthClient
    var scopes: String = OAuthConfig.scopes

    func run() async throws -> TokenSet {
        let pkce = makePKCE()
        let state = makeState()
        let nonce = makeNonce()
        let (redirectURI, wait) = try startLoopback()
        openURL(
            OAuthConfig.authorizeURL(
                redirectURI: redirectURI,
                challenge: pkce.challenge,
                state: state,
                nonce: nonce,
                scopes: scopes
            )
        )
        let code = try await wait()
        return try await oauth.exchangeCode(code, redirectURI: redirectURI, verifier: pkce.verifier)
    }
}
