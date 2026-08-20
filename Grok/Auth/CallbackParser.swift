import Foundation

enum CallbackParser {
    /// Extracts the authorization `code` from a loopback callback URL after validating `state`.
    static func parse(url: URL, expectedState: String) throws -> String {
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        let state = items.first { $0.name == "state" }?.value
        guard state == expectedState else {
            throw AuthError.stateMismatch
        }
        guard let code = items.first(where: { $0.name == "code" })?.value, !code.isEmpty else {
            throw AuthError.missingCode
        }
        return code
    }
}
