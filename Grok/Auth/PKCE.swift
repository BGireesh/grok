import CryptoKit
import Foundation

struct PKCE: Equatable, Sendable {
    var verifier: String
    var challenge: String

    /// Builds an S256 PKCE pair from raw entropy.
    /// - Parameter entropy: Typically 48 random bytes; encoded as unpadded base64url for the verifier.
    static func generate(entropy: [UInt8]) -> PKCE {
        let verifier = base64URLEncode(Data(entropy))
        let digest = SHA256.hash(data: Data(verifier.utf8))
        let challenge = base64URLEncode(Data(digest))
        return PKCE(verifier: verifier, challenge: challenge)
    }
}

private func base64URLEncode(_ data: Data) -> String {
    data.base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}
