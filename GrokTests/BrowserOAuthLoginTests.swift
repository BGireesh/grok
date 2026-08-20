import Foundation
import Testing
@testable import Grok

struct BrowserOAuthLoginTests {
    @Test func runExchangesCodeFromLoopback() async throws {
        let http = MockHTTP()
        let captured = RequestBox()
        http.onRequest = { req in
            captured.request = req
            return HTTPResponse(
                status: 200,
                headers: [:],
                body: Data(#"{"access_token":"a","refresh_token":"r","expires_in":120,"token_type":"Bearer"}"#.utf8)
            )
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let pkce = PKCE.generate(entropy: [UInt8](repeating: 1, count: 48))
        let opened = URLBox()
        let redirect = URL(string: "http://127.0.0.1:9/callback")!

        let login = BrowserOAuthLogin(
            makePKCE: { pkce },
            makeState: { "st" },
            makeNonce: { "nn" },
            startLoopback: { (redirect, { "the-code" }) },
            openURL: { opened.url = $0 },
            oauth: OAuthClient(http: http, clock: FixedClock(date: now))
        )
        let tokens = try await login.run()
        #expect(tokens.accessToken == "a")
        #expect(tokens.refreshToken == "r")
        #expect(tokens.expiresAt == now.addingTimeInterval(120))

        let url = try #require(opened.url)
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func query(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(query("state") == "st")
        #expect(query("nonce") == "nn")
        #expect(query("code_challenge") == pkce.challenge)
        #expect(query("redirect_uri") == redirect.absoluteString)
        #expect(query("client_id") == OAuthConfig.clientID)

        let req = try #require(captured.request)
        #expect(req.url == OAuthConfig.tokenEndpoint)
        let fields = formFields(req.body)
        #expect(fields["code"] == "the-code")
        #expect(fields["code_verifier"] == pkce.verifier)
        #expect(fields["redirect_uri"] == redirect.absoluteString)
        #expect(fields["grant_type"] == "authorization_code")
    }

    @Test func timedOutWaitDoesNotExchange() async {
        let http = MockHTTP()
        let exchanged = FlagBox()
        http.onRequest = { _ in
            exchanged.value = true
            return HTTPResponse(status: 200, headers: [:], body: Data())
        }
        let login = BrowserOAuthLogin(
            makePKCE: { PKCE.generate(entropy: [UInt8](repeating: 1, count: 48)) },
            makeState: { "st" },
            makeNonce: { "nn" },
            startLoopback: {
                (URL(string: "http://127.0.0.1:9/callback")!, { throw AuthError.timedOut })
            },
            openURL: { _ in },
            oauth: OAuthClient(http: http)
        )
        await #expect(throws: AuthError.timedOut) {
            _ = try await login.run()
        }
        #expect(exchanged.value == false)
    }

    @Test func startLoopbackErrorSurfacesWithoutOpeningURL() async {
        let http = MockHTTP()
        let opened = FlagBox()
        let exchanged = FlagBox()
        http.onRequest = { _ in
            exchanged.value = true
            return HTTPResponse(status: 200, headers: [:], body: Data())
        }
        let login = BrowserOAuthLogin(
            makePKCE: { PKCE.generate(entropy: [UInt8](repeating: 1, count: 48)) },
            makeState: { "st" },
            makeNonce: { "nn" },
            startLoopback: { throw AuthError.transport("loopback bind failed") },
            openURL: { _ in opened.value = true },
            oauth: OAuthClient(http: http)
        )
        await #expect(throws: AuthError.transport("loopback bind failed")) {
            _ = try await login.run()
        }
        #expect(opened.value == false)
        #expect(exchanged.value == false)
    }
}

private final class URLBox: @unchecked Sendable {
    var url: URL?
}

private final class FlagBox: @unchecked Sendable {
    var value = false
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
