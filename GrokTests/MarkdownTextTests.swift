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
