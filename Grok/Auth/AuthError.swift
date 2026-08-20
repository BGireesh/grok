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
}
