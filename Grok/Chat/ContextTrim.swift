import Foundation

enum ContextTrim {
    static func apply(_ turns: [ChatTurnInput], maxChars: Int) -> [ChatTurnInput] {
        guard !turns.isEmpty else { return turns }
        var result = turns
        while result.count > 1, characterCount(of: result) > maxChars {
            if hasDroppableCompletedPairPrefix(result) {
                result.removeFirst(2)
            } else {
                result.removeFirst()
            }
        }
        return result
    }

    /// Oldest completed user+assistant pair, only when dropping it still leaves the last turn.
    private static func hasDroppableCompletedPairPrefix(_ turns: [ChatTurnInput]) -> Bool {
        guard turns.count >= 3 else { return false }
        let first = turns[0]
        let second = turns[1]
        return first.role == .user
            && first.status == .complete
            && second.role == .assistant
            && second.status == .complete
    }

    private static func characterCount(of turns: [ChatTurnInput]) -> Int {
        turns.reduce(0) { $0 + characterCount(of: $1) }
    }

    private static func characterCount(of turn: ChatTurnInput) -> Int {
        turn.text.count + turn.extraTextParts.reduce(0) { $0 + $1.count }
    }
}
