import Foundation
import Testing
@testable import Grok

struct ContextTrimTests {
    @Test func dropsOldestPairsKeepsLatestUser() {
        let turns = [
            turn(.user, "user-one"),
            turn(.assistant, "asst-one"),
            turn(.user, "user-two"),
            turn(.assistant, "asst-two"),
            turn(.user, "user-three"),
            turn(.assistant, "asst-three"),
            turn(.user, "latest-user"),
        ]
        let trimmed = ContextTrim.apply(turns, maxChars: 12)
        #expect(trimmed.map(\.text) == ["latest-user"])
        #expect(trimmed.map(\.role) == [.user])
    }

    @Test func dropsCompletedPairRatherThanOrphaningLeadingAssistant() {
        let turns = [
            turn(.user, "old-user"),
            turn(.assistant, "asst-old"),
            turn(.user, "latest-user"),
        ]
        // old-user(8) + asst-old(8) + latest-user(11) = 27
        // asst-old + latest-user = 19, which fits maxChars 20.
        // Pair trim must drop (old-user, asst-old) together, not leave a dangling assistant.
        let trimmed = ContextTrim.apply(turns, maxChars: 20)
        #expect(trimmed.map(\.text) == ["latest-user"])
        #expect(trimmed.map(\.role) == [.user])
    }

    @Test func neverDropsLastTurnEvenWhenItExceedsMaxChars() {
        let last = turn(.user, String(repeating: "x", count: 50))
        let trimmed = ContextTrim.apply(
            [
                turn(.user, "old-user"),
                turn(.assistant, "old-asst"),
                last,
            ],
            maxChars: 5
        )
        #expect(trimmed.count == 1)
        #expect(trimmed[0].text == last.text)
        #expect(trimmed[0].role == .user)
    }
}

private func turn(_ role: Role, _ text: String) -> ChatTurnInput {
    ChatTurnInput(
        role: role,
        text: text,
        status: .complete,
        imageDataURLs: [],
        extraTextParts: [],
        encryptedReasoning: nil
    )
}
