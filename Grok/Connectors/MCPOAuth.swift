import Foundation

struct MCPOAuthDiscovery: Equatable, Sendable {
    var authorizationEndpoint: URL
    var tokenEndpoint: URL
    var registrationEndpoint: URL?
}

enum MCPOAuth {
    static func discover(http: any HTTPPerforming, mcpURL: URL) async throws -> MCPOAuthDiscovery {
        let origin = mcpURL.originURL
        let urls = [
            origin.appending(path: ".well-known/oauth-authorization-server"),
            origin.appending(path: ".well-known/openid-configuration"),
            mcpURL.appending(path: ".well-known/oauth-authorization-server"),
        ]
        var lastError: Error = MCPClientError.invalidResponse
        for url in urls {
            do {
                let response = try await http.perform(
                    HTTPRequest(method: "GET", url: url, headers: ["Accept": "application/json"], body: nil)
                )
                guard response.status == 200,
                      let obj = try JSONSerialization.jsonObject(with: response.body) as? [String: Any],
                      let auth = (obj["authorization_endpoint"] as? String).flatMap(URL.init(string:)),
                      let token = (obj["token_endpoint"] as? String).flatMap(URL.init(string:))
                else {
                    continue
                }
                let registration = (obj["registration_endpoint"] as? String).flatMap(URL.init(string:))
                return MCPOAuthDiscovery(
                    authorizationEndpoint: auth,
                    tokenEndpoint: token,
                    registrationEndpoint: registration
                )
            } catch {
                lastError = error
            }
        }
        throw lastError
    }

    static func register(
        http: any HTTPPerforming,
        endpoint: URL,
        redirectURI: URL
    ) async throws -> String {
        let body = try JSONSerialization.data(withJSONObject: [
            "client_name": AppIdentity.displayName,
            "redirect_uris": [redirectURI.absoluteString],
            "token_endpoint_auth_method": "none",
            "grant_types": ["authorization_code", "refresh_token"],
            "response_types": ["code"],
        ])
        let response = try await http.perform(
            HTTPRequest(
                method: "POST",
                url: endpoint,
                headers: ["Content-Type": "application/json", "Accept": "application/json"],
                body: body
            )
        )
        guard
            response.status < 300,
            let obj = try JSONSerialization.jsonObject(with: response.body) as? [String: Any],
            let clientID = obj["client_id"] as? String,
            !clientID.isEmpty
        else {
            throw MCPClientError.server("OAuth client registration failed")
        }
        return clientID
    }

    static func exchangeCode(
        http: any HTTPPerforming,
        tokenURL: URL,
        code: String,
        redirectURI: URL,
        verifier: String,
        clientID: String
    ) async throws -> TokenSet {
        let fields = [
            ("grant_type", "authorization_code"),
            ("code", code),
            ("redirect_uri", redirectURI.absoluteString),
            ("code_verifier", verifier),
            ("client_id", clientID),
        ]
        let body = fields
            .map { "\(encode($0.0))=\(encode($0.1))" }
            .joined(separator: "&")
            .data(using: .utf8)
        let response = try await http.perform(
            HTTPRequest(
                method: "POST",
                url: tokenURL,
                headers: [
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Accept": "application/json",
                ],
                body: body
            )
        )
        guard
            response.status < 300,
            let obj = try JSONSerialization.jsonObject(with: response.body) as? [String: Any],
            let access = obj["access_token"] as? String
        else {
            throw MCPClientError.server("OAuth token exchange failed")
        }
        let expires = obj["expires_in"] as? Int ?? 3600
        return TokenSet(
            accessToken: access,
            refreshToken: obj["refresh_token"] as? String,
            expiresAt: Date().addingTimeInterval(TimeInterval(expires)),
            tokenType: (obj["token_type"] as? String) ?? "Bearer",
            scopes: obj["scope"] as? String
        )
    }

    private static func encode(_ value: String) -> String {
        var allowed = CharacterSet.urlQueryAllowed
        allowed.remove(charactersIn: "+&=")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
}

private extension URL {
    var originURL: URL {
        var components = URLComponents()
        components.scheme = scheme
        components.host = host
        components.port = port
        return components.url ?? self
    }
}
