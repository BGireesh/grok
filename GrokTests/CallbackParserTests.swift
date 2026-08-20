import Testing
import Foundation
@testable import Grok

struct CallbackParserTests {
    @Test func extractsCodeWhenStateMatches() throws {
        let url = URL(string: "http://127.0.0.1:1234/callback?code=abc&state=xyz")!
        #expect(try CallbackParser.parse(url: url, expectedState: "xyz") == "abc")
    }

    @Test func rejectsStateMismatch() {
        let url = URL(string: "http://127.0.0.1:1234/callback?code=abc&state=nope")!
        #expect(throws: AuthError.stateMismatch) {
            try CallbackParser.parse(url: url, expectedState: "xyz")
        }
    }

    @Test func rejectsMissingCode() {
        let url = URL(string: "http://127.0.0.1:1234/callback?state=xyz")!
        #expect(throws: AuthError.missingCode) {
            try CallbackParser.parse(url: url, expectedState: "xyz")
        }
    }
}
