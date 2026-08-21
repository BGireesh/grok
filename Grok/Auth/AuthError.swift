enum AuthError: Error, Equatable, Sendable {
    case cancelled
    case timedOut
    case stateMismatch
    case missingCode
    case signedOut
    case notEntitled
    case invalidAPIKey
    case tokenExchange(String)
    case transport(String)

    static let notEntitledMessage =
        "Sign-in worked, but this account cannot use the API this way. Use an API key from console.x.ai."
}
