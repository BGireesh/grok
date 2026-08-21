import AppKit
import SwiftUI
import UniformTypeIdentifiers

struct MessageBubbleView: View {
    let message: Message
    var attachmentsRoot: URL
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

            generatedImageGrid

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
        let blocks = MarkdownText.blocks(message.text)
        return VStack(alignment: .leading, spacing: 10) {
            if blocks.isEmpty, showCursor {
                Text("▍")
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                let isLast = index == blocks.count - 1
                switch block {
                case .prose(let source):
                    (Text(MarkdownText.attributed(source)) + Text(showCursor && isLast ? "▍" : ""))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                case .code(let language, let code):
                    CodeBlockView(language: language, code: code, showCursor: showCursor && isLast)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder
    private var attachmentChips: some View {
        if !message.attachments.isEmpty {
            HStack(alignment: .top, spacing: 6) {
                ForEach(message.attachments, id: \.id) { attachment in
                    if attachment.kind == .image, let image = nsImage(for: attachment) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxWidth: 160, maxHeight: 120)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .onTapGesture { open(attachment) }
                            .contextMenu { attachmentMenu(attachment) }
                    } else {
                        Text(attachment.filename)
                            .font(.caption)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 3)
                            .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 4, style: .continuous))
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var generatedImageGrid: some View {
        let images = message.generatedImages
        if !images.isEmpty {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 160), spacing: 8)], spacing: 8) {
                ForEach(images, id: \.id) { attachment in
                    generatedImageCell(attachment)
                }
            }
        }
    }

    @ViewBuilder
    private func generatedImageCell(_ attachment: Attachment) -> some View {
        if let image = nsImage(for: attachment) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .frame(maxHeight: 280)
                .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                .onTapGesture { open(attachment) }
                .contextMenu { attachmentMenu(attachment) }
        }
    }

    @ViewBuilder
    private func attachmentMenu(_ attachment: Attachment) -> some View {
        Button("Save…") { save(attachment) }
        Button("Reveal in Finder") { reveal(attachment) }
    }

    private func fileURL(for attachment: Attachment) -> URL {
        attachmentsRoot.appendingPathComponent(attachment.relativePath)
    }

    private func nsImage(for attachment: Attachment) -> NSImage? {
        NSImage(contentsOf: fileURL(for: attachment))
    }

    private func open(_ attachment: Attachment) {
        NSWorkspace.shared.open(fileURL(for: attachment))
    }

    private func reveal(_ attachment: Attachment) {
        NSWorkspace.shared.activateFileViewerSelecting([fileURL(for: attachment)])
    }

    private func save(_ attachment: Attachment) {
        let source = fileURL(for: attachment)
        let panel = NSSavePanel()
        panel.canCreateDirectories = true
        panel.nameFieldStringValue = attachment.filename
        if let type = UTType(filenameExtension: (attachment.filename as NSString).pathExtension) {
            panel.allowedContentTypes = [type]
        }
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        if FileManager.default.fileExists(atPath: destination.path) {
            try? FileManager.default.removeItem(at: destination)
        }
        try? FileManager.default.copyItem(at: source, to: destination)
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

private struct CodeBlockView: View {
    var language: String?
    var code: String
    var showCursor: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(language?.isEmpty == false ? language! : "Code")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Copy") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(code, forType: .string)
                }
                .buttonStyle(.borderless)
            }
            Text(code + (showCursor ? "▍" : ""))
                .font(.system(.body, design: .monospaced))
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .padding(10)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
    }
}
