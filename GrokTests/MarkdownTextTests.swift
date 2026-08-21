import AppKit
import Foundation
import Testing
@testable import Grok

struct MarkdownTextTests {
    @Test func boldContainsBoldRun() {
        let attributed = MarkdownText.attributed("**bold**")
        #expect(String(attributed.characters).contains("bold"))
        #expect(hasBoldRun(attributed))
    }

    @Test func inlineCodeIsMonospaced() {
        let attributed = MarkdownText.attributed("`code`")
        #expect(String(attributed.characters).contains("code"))
        #expect(hasMonospacedRun(attributed))
    }

    @Test func linksParse() {
        let attributed = MarkdownText.attributed("[xAI](https://x.ai)")
        var found: URL?
        for run in attributed.runs {
            if let link = run.link {
                found = link
            }
        }
        #expect(found == URL(string: "https://x.ai"))
    }

    @Test func headingUsesLargerFontThanBody() {
        let attributed = MarkdownText.attributed("# Title\n\nbody")
        let titleSize = fontSize(in: attributed, containing: "Title")
        let bodySize = fontSize(in: attributed, containing: "body")
        #expect(titleSize != nil)
        #expect((titleSize ?? 0) > (bodySize ?? NSFont.systemFontSize))
    }

    @Test func unorderedListInsertsBullet() {
        let text = String(MarkdownText.attributed("- alpha\n- beta").characters)
        #expect(text.contains("•"))
        #expect(text.contains("alpha"))
        #expect(text.contains("beta"))
    }

    @Test func orderedListInsertsNumbers() {
        let text = String(MarkdownText.attributed("1. alpha\n2. beta").characters)
        #expect(text.contains("1."))
        #expect(text.contains("2."))
        #expect(text.contains("alpha"))
        #expect(text.contains("beta"))
    }

    @Test func blocksSplitFencedCode() {
        let blocks = MarkdownText.blocks("intro\n```swift\nlet x = 1\n```\noutro")
        #expect(blocks == [
            .prose("intro"),
            .code(language: "swift", text: "let x = 1"),
            .prose("outro"),
        ])
    }

    @Test func unclosedFenceIsCodeBlock() {
        let blocks = MarkdownText.blocks("intro\n```python\nprint(1)")
        #expect(blocks == [
            .prose("intro"),
            .code(language: "python", text: "print(1)"),
        ])
    }
}

private func hasBoldRun(_ attributed: AttributedString) -> Bool {
    for run in attributed.runs {
        if run.inlinePresentationIntent?.contains(.stronglyEmphasized) == true {
            return true
        }
    }
    return hasFont(in: attributed) { $0.fontDescriptor.symbolicTraits.contains(.bold) }
}

private func hasMonospacedRun(_ attributed: AttributedString) -> Bool {
    hasFont(in: attributed) { $0.isFixedPitch }
}

private func fontSize(in attributed: AttributedString, containing needle: String) -> CGFloat? {
    let ns = NSAttributedString(attributed)
    let range = (ns.string as NSString).range(of: needle)
    guard range.location != NSNotFound else { return nil }
    let font = ns.attribute(.font, at: range.location, effectiveRange: nil) as? NSFont
    return font?.pointSize
}

private func hasFont(in attributed: AttributedString, matching predicate: (NSFont) -> Bool) -> Bool {
    let ns = NSAttributedString(attributed)
    var found = false
    ns.enumerateAttribute(.font, in: NSRange(location: 0, length: ns.length)) { value, _, stop in
        guard let font = value as? NSFont, predicate(font) else { return }
        found = true
        stop.pointee = true
    }
    return found
}

struct MarkdownMatchTests {
    @Test func findsEveryOccurrence() {
        let ranges = MarkdownText.matchRanges(in: "one two one", query: "one")
        #expect(ranges.count == 2)
    }

    @Test func matchingIsCaseInsensitive() {
        #expect(MarkdownText.matchCount(in: "Grok and grok", query: "GROK") == 2)
    }

    @Test func matchesDoNotOverlap() {
        #expect(MarkdownText.matchCount(in: "aaaa", query: "aa") == 2)
    }

    @Test func blankQueryMatchesNothing() {
        #expect(MarkdownText.matchCount(in: "text", query: "   ") == 0)
    }

    @Test func emptySourceMatchesNothing() {
        #expect(MarkdownText.matchCount(in: "", query: "a") == 0)
    }

    @Test func missingNeedleMatchesNothing() {
        #expect(MarkdownText.matchCount(in: "hello", query: "zz") == 0)
    }
}
