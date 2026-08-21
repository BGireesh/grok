import SwiftUI

struct MessageBubbleView: View {
    let message: Message
    var isStreaming: Bool
    var showCursor: Bool
    var onRetry: (() -> Void)?

    @State private var thinkingExpanded = false

    var body: some View {
        VStack(alignment: message.role == .user ? .trailing : .leading, spacing: 8) {
            if message.role == .user {
                userBubble
            } else {
                assistantBlock
            }
        }
        .frame(maxWidth: .infinity, alignment: message.role == .user ? .trailing : .leading)
        .onAppear(perform: syncThinkingExpanded)
        .onChange(of: isStreaming) { wasStreaming, nowStreaming in
            let hasReasoning = !(message.reasoning ?? "").isEmpty
            if nowStreaming, hasReasoning {
                thinkingExpanded = true
            } else if wasStreaming, !nowStreaming {
                thinkingExpanded = false
            }
        }
        .onChange(of: message.reasoning) { _, _ in
            syncThinkingExpanded()
        }
    }

    private var userBubble: some View {
        HStack(alignment: .top, spacing: 8) {
            Spacer(minLength: 80)
            VStack(alignment: .trailing, spacing: 6) {
                Text(message.text)
                    .textSelection(.enabled)
                    .padding(.horizontal, 12)
                    .padding(.vertical, 8)
                    .background(.fill.tertiary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                attachmentChips
            }
        }
    }

    private var assistantBlock: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let reasoning = message.reasoning, !reasoning.isEmpty {
                DisclosureGroup(isExpanded: $thinkingExpanded) {
                    Text(reasoning)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                } label: {
                    Text(isStreaming ? "Thinking…" : "Thinking")
                        .font(.callout.weight(.medium))
                        .foregroundStyle(.secondary)
                }
            }

            assistantText

            citationPills

            if message.status == .error {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(message.errorMessage ?? "Something went wrong.")
                        .foregroundStyle(.red)
                    if let onRetry {
                        Button("Retry", action: onRetry)
                    }
                }
                .font(.callout)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var assistantText: some View {
        (Text(MarkdownText.attributed(message.text)) + Text(showCursor ? "▍" : ""))
            .textSelection(.enabled)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var attachmentChips: some View {
        if !message.attachments.isEmpty {
            HStack {
                ForEach(message.attachments, id: \.id) { attachment in
                    Text(attachment.filename)
                        .font(.caption)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 3)
                        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }
        }
    }

    @ViewBuilder
    private var citationPills: some View {
        let urls = citationURLs
        if !urls.isEmpty {
            HStack(spacing: 6) {
                ForEach(urls, id: \.absoluteString) { url in
                    Link(citationLabel(url), destination: url)
                        .font(.caption)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(.fill.quaternary, in: Capsule())
                }
            }
        }
    }

    private var citationURLs: [URL] {
        guard let data = message.citationsJSON,
              let strings = try? JSONSerialization.jsonObject(with: data) as? [String]
        else { return [] }
        var seen = Set<String>()
        var urls: [URL] = []
        for string in strings where seen.insert(string).inserted {
            if let url = URL(string: string) {
                urls.append(url)
            }
        }
        return urls
    }

    private func citationLabel(_ url: URL) -> String {
        url.host ?? url.absoluteString
    }

    private func syncThinkingExpanded() {
        let hasReasoning = !(message.reasoning ?? "").isEmpty
        if isStreaming, hasReasoning {
            thinkingExpanded = true
        } else if !isStreaming {
            thinkingExpanded = false
        }
    }
}
