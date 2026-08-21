import Foundation

/// Subsequence matching for the command palette and conversation switcher.
///
/// Scoring favours matches that start a word, run consecutively, and sit near
/// the front of the candidate — the order a person expects when they type
/// initials like "nc" for "New chat".
enum FuzzyMatch {
    struct Result: Equatable {
        var score: Int
        /// Offsets into the candidate that matched, for highlighting.
        var matched: [Int]
    }

    static func score(query: String, candidate: String) -> Result? {
        let needle = Array(query.lowercased().filter { !$0.isWhitespace })
        guard !needle.isEmpty else { return Result(score: 1, matched: []) }
        let hay = Array(candidate)
        let lowered = hay.map { Character($0.lowercased()) }
        guard needle.count <= hay.count else { return nil }

        var matched: [Int] = []
        var total = 0
        var searchIndex = 0
        var previousMatch = -2

        for character in needle {
            var found: Int?
            var cursor = searchIndex
            while cursor < lowered.count {
                if lowered[cursor] == character {
                    found = cursor
                    break
                }
                cursor += 1
            }
            guard let index = found else { return nil }

            var points = 10
            if index == previousMatch + 1 {
                points += 14
            }
            if isWordStart(hay, index) {
                points += 12
            }
            points -= min(index, 12)
            total += points
            matched.append(index)
            previousMatch = index
            searchIndex = index + 1
        }

        // A short candidate that consumed the whole query is a tighter match.
        total += max(0, 24 - (hay.count - needle.count))
        return Result(score: total, matched: matched)
    }

    private static func isWordStart(_ characters: [Character], _ index: Int) -> Bool {
        guard index > 0 else { return true }
        let previous = characters[index - 1]
        if previous.isWhitespace || previous == "-" || previous == "_" || previous == "." || previous == "/" {
            return true
        }
        return previous.isLowercase && characters[index].isUppercase
    }
}
