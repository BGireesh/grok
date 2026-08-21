import Foundation

struct UserInfo: Equatable, Codable, Sendable {
    var email: String?
    var name: String?
}

struct DeviceCode: Sendable {
    var deviceCode: String
    var userCode: String
    var verificationURL: URL
    var interval: TimeInterval
    var expiresIn: TimeInterval
}

struct OAuthClient: Sendable {
    var http: any HTTPPerforming
    var clock: any Clock

    init(http: any HTTPPerforming, clock: any Clock = SystemClock()) {
        self.http = http
        self.clock = clock
    }

    func exchangeCode(_ code: String, redirectURI: URL, verifier: String) async throws -> TokenSet {
        let response = try await postForm(
            url: OAuthConfig.tokenEndpoint,
            fields: [
                ("grant_type", "authorization_code"),
                ("code", code),
                ("redirect_uri", redirectURI.absoluteString),
                ("code_verifier", verifier),
                ("client_id", OAuthConfig.clientID),
            ]
        )
        return try parseTokenResponse(response)
    }

    func refresh(_ refreshToken: String) async throws -> TokenSet {
        let response = try await postForm(
            url: OAuthConfig.tokenEndpoint,
            fields: [
                ("grant_type", "refresh_token"),
                ("refresh_token", refreshToken),
                ("client_id", OAuthConfig.clientID),
            ]
        )
        return try parseTokenResponse(response)
    }

    func revoke(token: String) async {
        _ = try? await postForm(
            url: OAuthConfig.revokeEndpoint,
            fields: [
                ("token", token),
                ("client_id", OAuthConfig.clientID),
            ]
        )
    }

    func userInfo(accessToken: String) async throws -> UserInfo {
        let response = try await perform(
            HTTPRequest(
                method: "GET",
                url: OAuthConfig.userInfoEndpoint,
                headers: [
                    "Authorization": "Bearer \(accessToken)",
                    "Accept": "application/json",
                ],
                body: nil
            )
        )
        guard (200..<300).contains(response.status) else {
            throw AuthError.transport("userinfo http \(response.status)")
        }
        struct DTO: Decodable {
            var email: String?
            var name: String?
        }
        do {
            let dto = try JSONDecoder().decode(DTO.self, from: response.body)
            return UserInfo(email: dto.email, name: dto.name)
        } catch {
            throw AuthError.transport("invalid userinfo")
        }
    }

    func requestDeviceCode(scopes: String) async throws -> DeviceCode {
        let response = try await postForm(
            url: OAuthConfig.deviceEndpoint,
            fields: [
                ("client_id", OAuthConfig.clientID),
                ("scope", scopes),
            ]
        )
        guard (200..<300).contains(response.status) else {
            throw AuthError.tokenExchange(oauthErrorCode(from: response.body) ?? "http \(response.status)")
        }
        struct DTO: Decodable {
            var device_code: String
            var user_code: String
            var verification_uri: String?
            var verification_url: String?
            var interval: TimeInterval?
            var expires_in: TimeInterval?
        }
        guard let dto = try? JSONDecoder().decode(DTO.self, from: response.body) else {
            throw AuthError.tokenExchange("invalid device code response")
        }
        let urlString = dto.verification_uri ?? dto.verification_url
        guard let urlString, let url = URL(string: urlString) else {
            throw AuthError.tokenExchange("missing verification url")
        }
        return DeviceCode(
            deviceCode: dto.device_code,
            userCode: dto.user_code,
            verificationURL: url,
            interval: dto.interval ?? 5,
            expiresIn: dto.expires_in ?? 1800
        )
    }

    func pollDevice(deviceCode: String) async throws -> TokenSet? {
        let response = try await postForm(
            url: OAuthConfig.tokenEndpoint,
            fields: [
                ("grant_type", "urn:ietf:params:oauth:grant-type:device_code"),
                ("device_code", deviceCode),
                ("client_id", OAuthConfig.clientID),
            ]
        )
        let bodyText = String(data: response.body, encoding: .utf8) ?? ""
        if bodyText.contains("authorization_pending") || bodyText.contains("slow_down") {
            return nil
        }
        return try parseTokenResponse(response)
    }

    private func parseTokenResponse(_ response: HTTPResponse) throws -> TokenSet {
        let bodyText = String(data: response.body, encoding: .utf8) ?? ""
        if (response.status == 400 || response.status == 401), bodyText.contains("invalid_grant") {
            throw AuthError.signedOut
        }
        guard (200..<300).contains(response.status) else {
            throw AuthError.tokenExchange(oauthErrorCode(from: response.body) ?? "http \(response.status)")
        }
        struct DTO: Decodable {
            var access_token: String?
            var refresh_token: String?
            var expires_in: TimeInterval?
            var token_type: String?
            var scope: String?
        }
        guard let dto = try? JSONDecoder().decode(DTO.self, from: response.body),
              let access = dto.access_token, !access.isEmpty
        else {
            throw AuthError.tokenExchange("invalid token response")
        }
        return TokenSet(
            accessToken: access,
            refreshToken: dto.refresh_token,
            expiresAt: clock.now().addingTimeInterval(dto.expires_in ?? 3600),
            tokenType: dto.token_type ?? "Bearer",
            scopes: dto.scope
        )
    }

    private func postForm(url: URL, fields: [(String, String)]) async throws -> HTTPResponse {
        try await perform(
            HTTPRequest(
                method: "POST",
                url: url,
                headers: [
                    "Content-Type": "application/x-www-form-urlencoded",
                    "Accept": "application/json",
                ],
                body: formEncode(fields)
            )
        )
    }

    private func perform(_ request: HTTPRequest) async throws -> HTTPResponse {
        do {
            return try await http.perform(request)
        } catch let error as AuthError {
            throw error
        } catch {
            throw AuthError.transport(error.localizedDescription)
        }
    }
}

private func formEncode(_ fields: [(String, String)]) -> Data {
    func enc(_ value: String) -> String {
        var allowed = CharacterSet.alphanumerics
        allowed.insert(charactersIn: "-._~")
        return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
    }
    let query = fields.map { enc($0.0) + "=" + enc($0.1) }.joined(separator: "&")
    return Data(query.utf8)
}

private func oauthErrorCode(from body: Data) -> String? {
    struct Err: Decodable { var error: String? }
    return (try? JSONDecoder().decode(Err.self, from: body))?.error
}
