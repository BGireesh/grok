import Foundation

/// Renders a conversation as Markdown for export and clipboard copy.
enum ConversationMarkdown {
    struct Turn: Equatable {
        var role: Role
        var text: String
        var reasoning: String?
        var citations: [String]
        var attachments: [String]
    }

    static func render(title: String, modelID: String, turns: [Turn]) -> String {
        var lines: [String] = ["# \(title)", "", "`\(modelID)`", ""]
        for turn in turns {
            lines.append("## \(heading(for: turn.role))")
            lines.append("")
            if !turn.attachments.isEmpty {
                lines.append("Attached: " + turn.attachments.map { "`\($0)`" }.joined(separator: ", "))
                lines.append("")
            }
            if let reasoning = turn.reasoning?.trimmingCharacters(in: .whitespacesAndNewlines),
               !reasoning.isEmpty
            {
                lines.append("<details><summary>Reasoning</summary>")
                lines.append("")
                lines.append(reasoning)
                lines.append("")
                lines.append("</details>")
                lines.append("")
            }
            let text = turn.text.trimmingCharacters(in: .whitespacesAndNewlines)
            lines.append(text.isEmpty ? "_(no content)_" : text)
            lines.append("")
            if !turn.citations.isEmpty {
                for citation in turn.citations {
                    lines.append("- <\(citation)>")
                }
                lines.append("")
            }
        }
        return lines.joined(separator: "\n")
    }

    static func turns(from messages: [Message]) -> [Turn] {
        messages.map { message in
            Turn(
                role: message.role,
                text: message.text,
                reasoning: message.reasoning,
                citations: citations(message.citationsJSON),
                attachments: message.attachments.map(\.filename)
            )
        }
    }

    static func citations(_ data: Data?) -> [String] {
        guard let data,
              let strings = try? JSONSerialization.jsonObject(with: data) as? [String]
        else { return [] }
        var seen = Set<String>()
        return strings.filter { seen.insert($0).inserted }
    }

    /// A filesystem-safe filename stem derived from the conversation title.
    static func filename(for title: String) -> String {
        let allowed = title.map { character -> Character in
            if character.isLetter || character.isNumber { return character }
            return "-"
        }
        let collapsed = String(allowed)
            .split(separator: "-", omittingEmptySubsequences: true)
            .joined(separator: "-")
        let trimmed = String(collapsed.prefix(60))
        return trimmed.isEmpty ? "conversation" : trimmed
    }

    private static func heading(for role: Role) -> String {
        switch role {
        case .user: "You"
        case .assistant: "Grok"
        case .system: "System"
        }
    }
}
