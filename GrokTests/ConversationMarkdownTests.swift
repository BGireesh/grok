import Foundation
import Testing
@testable import Grok

struct ConversationMarkdownTests {
    @Test func rendersTitleAndModel() {
        let output = ConversationMarkdown.render(title: "Ship it", modelID: "grok-4.6", turns: [])
        #expect(output.hasPrefix("# Ship it"))
        #expect(output.contains("`grok-4.6`"))
    }

    @Test func rendersRoleHeadings() {
        let output = ConversationMarkdown.render(
            title: "T",
            modelID: "m",
            turns: [
                .init(role: .user, text: "hi", reasoning: nil, citations: [], attachments: []),
                .init(role: .assistant, text: "hello", reasoning: nil, citations: [], attachments: []),
            ]
        )
        #expect(output.contains("## You"))
        #expect(output.contains("## Grok"))
        #expect(output.contains("hello"))
    }

    @Test func reasoningIsCollapsed() {
        let output = ConversationMarkdown.render(
            title: "T",
            modelID: "m",
            turns: [.init(role: .assistant, text: "a", reasoning: "because", citations: [], attachments: [])]
        )
        #expect(output.contains("<details><summary>Reasoning</summary>"))
        #expect(output.contains("because"))
    }

    @Test func blankReasoningIsOmitted() {
        let output = ConversationMarkdown.render(
            title: "T",
            modelID: "m",
            turns: [.init(role: .assistant, text: "a", reasoning: "   ", citations: [], attachments: [])]
        )
        #expect(!output.contains("<details>"))
    }

    @Test func citationsBecomeAutolinks() {
        let output = ConversationMarkdown.render(
            title: "T",
            modelID: "m",
            turns: [
                .init(
                    role: .assistant,
                    text: "a",
                    reasoning: nil,
                    citations: ["https://x.ai"],
                    attachments: []
                ),
            ]
        )
        #expect(output.contains("- <https://x.ai>"))
    }

    @Test func attachmentsAreListed() {
        let output = ConversationMarkdown.render(
            title: "T",
            modelID: "m",
            turns: [.init(role: .user, text: "look", reasoning: nil, citations: [], attachments: ["a.png"])]
        )
        #expect(output.contains("Attached: `a.png`"))
    }

    @Test func emptyTextIsMarked() {
        let output = ConversationMarkdown.render(
            title: "T",
            modelID: "m",
            turns: [.init(role: .assistant, text: "  ", reasoning: nil, citations: [], attachments: [])]
        )
        #expect(output.contains("_(no content)_"))
    }

    @Test func citationsDeduplicate() throws {
        let data = try JSONSerialization.data(withJSONObject: ["https://a", "https://a", "https://b"])
        #expect(ConversationMarkdown.citations(data) == ["https://a", "https://b"])
    }

    @Test func citationsFromNilIsEmpty() {
        #expect(ConversationMarkdown.citations(nil).isEmpty)
    }

    @Test func filenameStripsPunctuation() {
        #expect(ConversationMarkdown.filename(for: "Why: does / this fail?") == "Why-does-this-fail")
    }

    @Test func filenameFallsBackWhenEmpty() {
        #expect(ConversationMarkdown.filename(for: "???") == "conversation")
    }

    @Test func filenameIsCapped() {
        let long = String(repeating: "a", count: 200)
        #expect(ConversationMarkdown.filename(for: long).count == 60)
    }
}
