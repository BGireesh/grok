import Testing
import Foundation
@testable import Grok

struct PKCETests {
    @Test func challengeIsS256OfVerifier() throws {
        let entropy = [UInt8](repeating: 1, count: 48)
        let pkce = PKCE.generate(entropy: entropy)
        #expect(!pkce.verifier.isEmpty)
        #expect(pkce.challenge != pkce.verifier)
        #expect(!pkce.verifier.contains("+"))
        #expect(!pkce.verifier.contains("/"))
        #expect(!pkce.challenge.contains("="))
    }

    @Test func sameEntropySameOutput() {
        let entropy = [UInt8](0..<48)
        #expect(PKCE.generate(entropy: entropy) == PKCE.generate(entropy: entropy))
    }
}

struct OAuthConfigTests {
    @Test func authorizeURLContainsRequiredQueryItems() throws {
        let redirect = URL(string: "http://127.0.0.1:9999/callback")!
        let url = OAuthConfig.authorizeURL(
            redirectURI: redirect,
            challenge: "chal",
            state: "st",
            nonce: "nn"
        )
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        func q(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(q("response_type") == "code")
        #expect(q("client_id") == OAuthConfig.clientID)
        #expect(q("redirect_uri") == redirect.absoluteString)
        #expect(q("scope") == OAuthConfig.scopes)
        #expect(q("code_challenge") == "chal")
        #expect(q("code_challenge_method") == "S256")
        #expect(q("state") == "st")
        #expect(q("nonce") == "nn")
        #expect(q("plan") == "generic")
    }
}
