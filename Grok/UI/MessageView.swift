import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// One turn, set as a document rather than a chat bubble.
///
/// A narrow mono rail on the left carries the turn number for prompts and a
/// state glyph for replies; it is also what the keyboard selection highlights,
/// so browsing with j/k has a fixed thing to look at.
struct MessageView: View {
    let message: Message
    var turnNumber: Int?
    var attachmentsRoot: URL
    var isStreaming: Bool
    var showCursor: Bool
    var isSelected: Bool
    var readingFont: ReadingFont
    var highlight: String
    var onRetry: (() -> Void)?

    @Binding var reasoningExpanded: Bool

    var body: some View {
        HStack(alignment: .top, spacing: 0) {
            gutter
            VStack(alignment: .leading, spacing: 8) {
                if message.role == .user {
                    prompt
                } else {
                    reply
                }
            }
            .frame(maxWidth: Theme.readingMeasure, alignment: .leading)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 7)
        .padding(.trailing, 12)
        .background(alignment: .leading) {
            if isSelected {
                HStack(spacing: 0) {
                    RoundedRectangle(cornerRadius: 1.5, style: .continuous)
                        .fill(Theme.iris)
                        .frame(width: 2.5)
                    Rectangle()
                        .fill(Theme.tint(Theme.iris, 0.055))
                }
            }
        }
    }

    // MARK: Rail

    private var gutter: some View {
        VStack(spacing: 0) {
            switch message.role {
            case .user:
                Text(turnNumber.map { String(format: "%02d", $0) } ?? "··")
                    .font(Theme.monoSmall)
                    .foregroundStyle(isSelected ? Theme.iris : Theme.inkFaint)
            case .assistant, .system:
                stateGlyph
            }
            Spacer(minLength: 0)
        }
        .frame(width: Theme.gutter, alignment: .center)
        .padding(.top, message.role == .user ? 9 : 6)
    }

    @ViewBuilder
    private var stateGlyph: some View {
        if message.status == .error {
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 9))
                .foregroundStyle(Theme.coral)
        } else if isStreaming {
            StatusDot(color: Theme.iris, pulsing: true)
        } else if message.status == .cancelled {
            Image(systemName: "stop.fill")
                .font(.system(size: 8))
                .foregroundStyle(Theme.inkTertiary)
        } else {
            Image(systemName: "diamond.fill")
                .font(.system(size: 6))
                .foregroundStyle(isSelected ? Theme.iris : Theme.inkFaint)
        }
    }

    // MARK: Prompt

    private var prompt: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(tinted(AttributedString(message.text)))
                .font(readingFont.body(14.5))
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .fill(Theme.tint(Theme.iris, 0.10))
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                                .strokeBorder(Theme.tint(Theme.iris, 0.22), lineWidth: 1)
                        }
                }
            attachmentChips
        }
    }

    // MARK: Reply

    private var reply: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let reasoning = message.reasoning, !reasoning.isEmpty {
                reasoningBlock(reasoning)
            }
            replyText
            generatedImages
            citations
            if message.status == .error {
                errorRow
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reasoningBlock(_ reasoning: String) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Button {
                withAnimation(.easeOut(duration: 0.16)) { reasoningExpanded.toggle() }
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: reasoningExpanded ? "chevron.down" : "chevron.right")
                        .font(.system(size: 8, weight: .bold))
                    Text(isStreaming ? "Thinking" : "Thought")
                        .font(Theme.labelSmall)
                    if isStreaming {
                        StatusDot(color: Theme.amber, pulsing: true)
                    }
                }
                .foregroundStyle(Theme.amber)
            }
            .buttonStyle(.plain)
            .help("Show or hide reasoning")

            if reasoningExpanded {
                HStack(alignment: .top, spacing: 10) {
                    RoundedRectangle(cornerRadius: 1, style: .continuous)
                        .fill(Theme.tint(Theme.amber, 0.35))
                        .frame(width: 2)
                    Text(reasoning)
                        .font(readingFont.body(13))
                        .foregroundStyle(Theme.inkSecondary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .transition(.opacity)
            }
        }
    }

    private var replyText: some View {
        let blocks = MarkdownText.blocks(message.text)
        let style = MarkdownText.Style(
            size: 15.5,
            design: readingFont == .serif ? .serif : .default
        )
        return VStack(alignment: .leading, spacing: 12) {
            if blocks.isEmpty, showCursor {
                Text("▌").foregroundStyle(Theme.iris)
            }
            ForEach(Array(blocks.enumerated()), id: \.offset) { index, block in
                let isLast = index == blocks.count - 1
                switch block {
                case .prose(let source):
                    (
                        Text(tinted(MarkdownText.attributed(source, style: style)))
                            + Text(showCursor && isLast ? "▌" : "").foregroundColor(Theme.iris)
                    )
                    .font(readingFont.body())
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(4.5)
                    .textSelection(.enabled)
                    .frame(maxWidth: .infinity, alignment: .leading)
                case .code(let language, let code):
                    CodeBlock(language: language, code: code, showCursor: showCursor && isLast)
                }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var errorRow: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            Text(message.errorMessage ?? "Something went wrong.")
                .font(Theme.label)
                .foregroundStyle(Theme.coral)
            if let onRetry {
                Button(action: onRetry) {
                    HStack(spacing: 5) {
                        Image(systemName: "arrow.clockwise")
                            .font(.system(size: 10, weight: .semibold))
                        Text("Try again").font(Theme.labelSmall)
                        Keycap(glyph: "R")
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.ink)
            }
        }
        .padding(.horizontal, 11)
        .padding(.vertical, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(Theme.tint(Theme.coral, 0.09))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .strokeBorder(Theme.tint(Theme.coral, 0.24), lineWidth: 1)
                }
        }
    }

    // MARK: Attachments and images

    @ViewBuilder
    private var attachmentChips: some View {
        if !message.attachments.isEmpty {
            HStack(spacing: 6) {
                ForEach(message.attachments, id: \.id) { attachment in
                    if attachment.kind == .image, let image = nsImage(for: attachment) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFill()
                            .frame(width: 96, height: 72)
                            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: 8, style: .continuous)
                                    .strokeBorder(Theme.hairline, lineWidth: 1)
                            }
                            .onTapGesture { open(attachment) }
                            .contextMenu { attachmentMenu(attachment) }
                    } else {
                        Chip(text: attachment.filename, symbol: symbol(for: attachment.kind))
                            .onTapGesture { open(attachment) }
                            .contextMenu { attachmentMenu(attachment) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var generatedImages: some View {
        let images = message.generatedImages
        if !images.isEmpty {
            LazyVGrid(
                columns: [GridItem(.adaptive(minimum: 190), spacing: 10)],
                alignment: .leading,
                spacing: 10
            ) {
                ForEach(images, id: \.id) { attachment in
                    if let image = nsImage(for: attachment) {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .frame(maxHeight: 300)
                            .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
                            .overlay {
                                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                                    .strokeBorder(Theme.hairline, lineWidth: 1)
                            }
                            .onTapGesture { open(attachment) }
                            .contextMenu { attachmentMenu(attachment) }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var citations: some View {
        let urls = MessageView.citationURLs(message)
        if !urls.isEmpty {
            // Sources are an ordered reference list, so they are numbered.
            FlowRow(spacing: 6) {
                ForEach(Array(urls.enumerated()), id: \.element.absoluteString) { index, url in
                    Link(destination: url) {
                        HStack(spacing: 5) {
                            Text("\(index + 1)")
                                .font(Theme.monoSmall)
                                .foregroundStyle(Theme.inkTertiary)
                            Text(url.host ?? url.absoluteString)
                                .font(Theme.labelSmall)
                                .foregroundStyle(Theme.inkSecondary)
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(Capsule(style: .continuous).fill(Theme.hairline))
                    }
                    .buttonStyle(.plain)
                    .help(url.absoluteString)
                }
            }
        }
    }

    @ViewBuilder
    private func attachmentMenu(_ attachment: Attachment) -> some View {
        Button("Open") { open(attachment) }
        Button("Save…") { save(attachment) }
        Button("Reveal in Finder") { reveal(attachment) }
    }

    // MARK: Helpers

    private func tinted(_ attributed: AttributedString) -> AttributedString {
        guard !highlight.trimmingCharacters(in: .whitespaces).isEmpty else { return attributed }
        var copy = attributed
        let plain = String(copy.characters)
        for range in MarkdownText.matchRanges(in: plain, query: highlight) {
            guard let lower = AttributedString.Index(range.lowerBound, within: copy),
                  let upper = AttributedString.Index(range.upperBound, within: copy)
            else { continue }
            copy[lower..<upper].backgroundColor = Theme.tint(Theme.amber, 0.32)
            copy[lower..<upper].foregroundColor = Theme.ink
        }
        return copy
    }

    private func symbol(for kind: AttachmentKind) -> String {
        switch kind {
        case .image: "photo"
        case .pdf: "doc.richtext"
        case .text: "doc.plaintext"
        case .other: "doc"
        }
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

    static func citationURLs(_ message: Message) -> [URL] {
        ConversationMarkdown.citations(message.citationsJSON).compactMap(URL.init(string:))
    }
}

// MARK: - Code

struct CodeBlock: View {
    var language: String?
    var code: String
    var showCursor: Bool

    @State private var copied = false
    @State private var hovering = false

    private var lineCount: Int {
        max(1, code.split(separator: "\n", omittingEmptySubsequences: false).count)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 8) {
                Text((language?.isEmpty == false ? language! : "text").lowercased())
                    .font(Theme.monoSmall)
                    .foregroundStyle(Theme.inkSecondary)
                Text("\(lineCount) \(lineCount == 1 ? "line" : "lines")")
                    .font(Theme.monoSmall)
                    .foregroundStyle(Theme.inkFaint)
                Spacer()
                Button(action: copy) {
                    HStack(spacing: 4) {
                        Image(systemName: copied ? "checkmark" : "doc.on.doc")
                            .font(.system(size: 9.5, weight: .semibold))
                        Text(copied ? "Copied" : "Copy")
                            .font(Theme.labelSmall)
                    }
                    .foregroundStyle(copied ? Theme.teal : Theme.inkSecondary)
                }
                .buttonStyle(.plain)
                .opacity(hovering || copied ? 1 : 0.35)
                .help("Copy this block")
            }
            .padding(.horizontal, 11)
            .padding(.vertical, 6)
            .background(Theme.hairline)

            ScrollView(.horizontal, showsIndicators: false) {
                Text(code + (showCursor ? "▌" : ""))
                    .font(Theme.mono(12.5))
                    .foregroundStyle(Theme.ink)
                    .lineSpacing(3)
                    .textSelection(.enabled)
                    .padding(11)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .fill(Theme.sunken)
        }
        .clipShape(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                .strokeBorder(Theme.hairline, lineWidth: 1)
        }
        .onHover { hovering = $0 }
    }

    private func copy() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(code, forType: .string)
        copied = true
        Task {
            try? await Task.sleep(for: .seconds(1.4))
            copied = false
        }
    }
}

// MARK: - Layout

/// Wraps children onto new lines instead of clipping them, for citation pills.
struct FlowRow: Layout {
    var spacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? .infinity
        var rowWidth: CGFloat = 0
        var rowHeight: CGFloat = 0
        var total = CGSize(width: 0, height: 0)
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if rowWidth > 0, rowWidth + spacing + size.width > width {
                total.width = max(total.width, rowWidth)
                total.height += rowHeight + spacing
                rowWidth = size.width
                rowHeight = size.height
            } else {
                rowWidth += rowWidth > 0 ? spacing + size.width : size.width
                rowHeight = max(rowHeight, size.height)
            }
        }
        total.width = max(total.width, rowWidth)
        total.height += rowHeight
        return total
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        var y = bounds.minY
        var rowHeight: CGFloat = 0
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if x > bounds.minX, x + size.width > bounds.maxX {
                x = bounds.minX
                y += rowHeight + spacing
                rowHeight = 0
            }
            subview.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing
            rowHeight = max(rowHeight, size.height)
        }
    }
}
