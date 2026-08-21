import AppKit
import Foundation

enum MarkdownText {
    static func attributed(_ source: String) -> AttributedString {
        let options = AttributedString.MarkdownParsingOptions(
            interpretedSyntax: .full,
            failurePolicy: .returnPartiallyParsedIfPossible
        )
        var parsed: AttributedString
        do {
            parsed = try AttributedString(markdown: source, options: options)
        } catch {
            return AttributedString(source)
        }
        applyCodeAndBoldFonts(&parsed)
        return parsed
    }

    private static func applyCodeAndBoldFonts(_ attributed: inout AttributedString) {
        var codeRanges: [Range<AttributedString.Index>] = []
        var boldRanges: [Range<AttributedString.Index>] = []
        for run in attributed.runs {
            if isCode(run) {
                codeRanges.append(run.range)
            } else if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
                boldRanges.append(run.range)
            }
        }
        guard !codeRanges.isEmpty || !boldRanges.isEmpty else { return }

        let output = NSMutableAttributedString(attributedString: NSAttributedString(attributed))
        let codeFont = NSFont.monospacedSystemFont(ofSize: NSFont.systemFontSize, weight: .regular)
        let boldFont = NSFont.boldSystemFont(ofSize: NSFont.systemFontSize)
        for range in codeRanges {
            output.addAttribute(.font, value: codeFont, range: NSRange(range, in: attributed))
        }
        for range in boldRanges {
            output.addAttribute(.font, value: boldFont, range: NSRange(range, in: attributed))
        }
        attributed = AttributedString(output)
    }

    private static func isCode(_ run: AttributedString.Runs.Run) -> Bool {
        if run.inlinePresentationIntent?.contains(.code) == true {
            return true
        }
        guard let intent = run.presentationIntent else { return false }
        return intent.components.contains { component in
            if case .codeBlock = component.kind { return true }
            return false
        }
    }
}
