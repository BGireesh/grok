import AppKit
import Foundation

enum MarkdownText {
    enum Block: Equatable {
        case prose(String)
        case code(language: String?, text: String)
    }

    static func blocks(_ source: String) -> [Block] {
        let lines = source.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        var blocks: [Block] = []
        var proseLines: [String] = []
        var index = 0

        func flushProse() {
            let text = proseLines.joined(separator: "\n").trimmingCharacters(in: .newlines)
            if !text.isEmpty {
                blocks.append(.prose(text))
            }
            proseLines.removeAll(keepingCapacity: true)
        }

        while index < lines.count {
            if let fence = openingFence(lines[index]) {
                flushProse()
                index += 1
                var codeLines: [String] = []
                while index < lines.count {
                    if isClosingFence(lines[index], matching: fence) {
                        index += 1
                        break
                    }
                    codeLines.append(lines[index])
                    index += 1
                }
                blocks.append(.code(language: fence.language, text: codeLines.joined(separator: "\n")))
            } else {
                proseLines.append(lines[index])
                index += 1
            }
        }
        flushProse()
        return blocks
    }

    /// How baked-in runs (headings, bold, inline code) should be drawn so they
    /// stay in the same family as the surrounding prose.
    struct Style: Equatable {
        var size: CGFloat = NSFont.systemFontSize
        var design: NSFontDescriptor.SystemDesign = .default

        static let `default` = Style()
    }

    static func attributed(_ source: String, style: Style = .default) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        let parsed: AttributedString
        do {
            parsed = try AttributedString(markdown: source, options: options)
        } catch {
            return AttributedString(source)
        }
        return applyPresentation(parsed, style: style)
    }

    private struct Fence {
        var character: Character
        var length: Int
        var language: String?
    }

    private static func openingFence(_ line: String) -> Fence? {
        let (indent, rest) = stripFenceIndent(line)
        guard indent < 4, let first = rest.first, first == "`" || first == "~" else { return nil }
        var length = 0
        var cursor = rest.startIndex
        while cursor < rest.endIndex, rest[cursor] == first {
            length += 1
            cursor = rest.index(after: cursor)
        }
        guard length >= 3 else { return nil }
        let info = rest[cursor...].trimmingCharacters(in: .whitespaces)
        if first == "`", info.contains("`") { return nil }
        let language = info.split(whereSeparator: \.isWhitespace).first.map(String.init)
        return Fence(
            character: first,
            length: length,
            language: (language?.isEmpty == false) ? language : nil
        )
    }

    private static func isClosingFence(_ line: String, matching fence: Fence) -> Bool {
        let (indent, rest) = stripFenceIndent(line)
        guard indent < 4 else { return false }
        var length = 0
        var cursor = rest.startIndex
        while cursor < rest.endIndex, rest[cursor] == fence.character {
            length += 1
            cursor = rest.index(after: cursor)
        }
        guard length >= fence.length else { return false }
        return rest[cursor...].trimmingCharacters(in: .whitespaces).isEmpty
    }

    private static func stripFenceIndent(_ line: String) -> (Int, Substring) {
        var indent = 0
        var cursor = line.startIndex
        while cursor < line.endIndex, line[cursor] == " ", indent < 4 {
            indent += 1
            cursor = line.index(after: cursor)
        }
        return (indent, line[cursor...])
    }

    private static func applyPresentation(_ attributed: AttributedString, style: Style) -> AttributedString {
        var prefixes: [Int: String] = [:]
        var fonts: [(range: NSRange, font: NSFont)] = []
        var seenListItems: Set<Int> = []
        var seenBreaks: Set<Int> = []

        for run in attributed.runs {
            let nsRange = NSRange(run.range, in: attributed)
            let intent = run.presentationIntent
            if isCode(run) {
                fonts.append((
                    nsRange,
                    NSFont.monospacedSystemFont(ofSize: style.size - 1.5, weight: .regular)
                ))
            } else if let level = headerLevel(intent) {
                fonts.append((nsRange, headingFont(level: level, style: style)))
            } else if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                fonts.append((nsRange, resolved(size: style.size, weight: .bold, design: style.design)))
            }

            if nsRange.location > 0,
               let breakID = blockIdentity(intent),
               seenBreaks.insert(breakID).inserted
            {
                prefixes[nsRange.location, default: ""] += "\n"
            }

            guard let intent else { continue }
            for component in intent.components {
                if case .listItem(let ordinal) = component.kind,
                   seenListItems.insert(component.identity).inserted
                {
                    let ordered = intent.components.contains { component in
                        if case .orderedList = component.kind { return true }
                        return false
                    }
                    prefixes[nsRange.location, default: ""] += ordered ? "\(ordinal). " : "• "
                }
            }
        }

        let output = NSMutableAttributedString(attributedString: NSAttributedString(attributed))
        for span in fonts {
            guard span.range.location != NSNotFound, NSMaxRange(span.range) <= output.length else { continue }
            output.addAttribute(.font, value: span.font, range: span.range)
        }
        for location in prefixes.keys.sorted(by: >) {
            guard location <= output.length, let text = prefixes[location] else { continue }
            output.insert(NSAttributedString(string: text), at: location)
        }
        return AttributedString(output)
    }

    private static func isCode(_ run: AttributedString.Runs.Run) -> Bool {
        if run.inlinePresentationIntent?.contains(.code) == true {
            return true
        }
        return kind(run.presentationIntent) { kind in
            if case .codeBlock = kind { return true }
            return false
        }
    }

    private static func headerLevel(_ intent: PresentationIntent?) -> Int? {
        guard let intent else { return nil }
        for component in intent.components {
            if case .header(let level) = component.kind {
                return level
            }
        }
        return nil
    }

    private static func blockIdentity(_ intent: PresentationIntent?) -> Int? {
        guard let intent else { return nil }
        for component in intent.components {
            if case .listItem = component.kind { return component.identity }
        }
        for component in intent.components {
            if case .header = component.kind { return component.identity }
        }
        for component in intent.components {
            if case .paragraph = component.kind { return component.identity }
        }
        return intent.components.last?.identity
    }

    private static func kind(_ intent: PresentationIntent?, matches: (PresentationIntent.Kind) -> Bool) -> Bool {
        guard let intent else { return false }
        return intent.components.contains { matches($0.kind) }
    }

    private static func headingFont(level: Int, style: Style) -> NSFont {
        let scale: CGFloat
        switch level {
        case 1: scale = 1.62
        case 2: scale = 1.38
        case 3: scale = 1.16
        case 4: scale = 1.04
        default: scale = 0.94
        }
        return resolved(
            size: (style.size * scale).rounded(),
            weight: .semibold,
            design: style.design
        )
    }

    /// Builds a face in the requested family, falling back to the system face if
    /// the descriptor cannot be resolved.
    private static func resolved(
        size: CGFloat,
        weight: NSFont.Weight,
        design: NSFontDescriptor.SystemDesign
    ) -> NSFont {
        let base = NSFont.systemFont(ofSize: size, weight: weight)
        guard design != .default,
              let descriptor = base.fontDescriptor.withDesign(design),
              let font = NSFont(descriptor: descriptor, size: size)
        else { return base }
        return font
    }
}

extension MarkdownText {
    /// Case-insensitive, non-overlapping matches, used by find-in-chat to count
    /// hits and to tint them inside rendered prose.
    static func matchRanges(in source: String, query: String) -> [Range<String.Index>] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty, !source.isEmpty else { return [] }
        var ranges: [Range<String.Index>] = []
        var searchStart = source.startIndex
        while searchStart < source.endIndex,
              let found = source.range(
                  of: needle,
                  options: [.caseInsensitive, .diacriticInsensitive],
                  range: searchStart..<source.endIndex
              )
        {
            ranges.append(found)
            searchStart = found.upperBound
        }
        return ranges
    }

    static func matchCount(in source: String, query: String) -> Int {
        matchRanges(in: source, query: query).count
    }
}
