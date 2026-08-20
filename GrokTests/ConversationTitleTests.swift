import Testing
@testable import Grok

struct ConversationTitleTests {
    @Test func collapsedWhitespace() {
        #expect(ConversationTitle.make(from: "  hello   world  ") == "hello world")
    }

    @Test func eightyGraphemesTruncateToSixty() {
        let input = String(repeating: "a", count: 80)
        #expect(ConversationTitle.make(from: input) == String(repeating: "a", count: 60))
    }

    @Test func truncationCountsGraphemeClusters() {
        let cluster = "e\u{0301}"
        let input = String(repeating: cluster, count: 80)
        let result = ConversationTitle.make(from: input)
        #expect(result.count == 60)
        #expect(Array(result) == Array(repeating: Character(cluster), count: 60))
    }

    @Test func emptyBecomesNewChat() {
        #expect(ConversationTitle.make(from: "") == "New chat")
    }

    @Test func whitespaceOnlyBecomesNewChat() {
        #expect(ConversationTitle.make(from: "  \n\t  ") == "New chat")
    }

    @Test func customMaxGraphemes() {
        #expect(ConversationTitle.make(from: "hello world", maxGraphemes: 5) == "hello")
    }
}
