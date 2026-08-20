import Foundation

enum ConversationTitle {
    static func make(from firstUserLine: String, maxGraphemes: Int = 60) -> String {
        let collapsed = firstUserLine.split { $0.isWhitespace }.joined(separator: " ")
        guard !collapsed.isEmpty else { return "New chat" }
        guard collapsed.count > maxGraphemes else { return collapsed }
        return String(collapsed.prefix(maxGraphemes))
    }
}
