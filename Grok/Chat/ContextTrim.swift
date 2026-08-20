import Foundation

enum ContextTrim {
    static func apply(_ turns: [ChatTurnInput], maxChars: Int) -> [ChatTurnInput] {
        guard !turns.isEmpty else { return turns }
        var result = turns
        while result.count > 1, characterCount(of: result) > maxChars {
            result.removeFirst()
        }
        return result
    }

    private static func characterCount(of turns: [ChatTurnInput]) -> Int {
        turns.reduce(0) { $0 + characterCount(of: $1) }
    }

    private static func characterCount(of turn: ChatTurnInput) -> Int {
        turn.text.count + turn.extraTextParts.reduce(0) { $0 + $1.count }
    }
}
