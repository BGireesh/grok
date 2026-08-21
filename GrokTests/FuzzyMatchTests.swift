import Testing
@testable import Grok

struct FuzzyMatchTests {
    @Test func emptyQueryMatchesEverything() {
        let result = FuzzyMatch.score(query: "", candidate: "New chat")
        #expect(result != nil)
        #expect(result?.matched.isEmpty == true)
    }

    @Test func subsequenceMatches() {
        let result = FuzzyMatch.score(query: "nc", candidate: "New chat")
        #expect(result?.matched == [0, 4])
    }

    @Test func nonSubsequenceFails() {
        #expect(FuzzyMatch.score(query: "zq", candidate: "New chat") == nil)
    }

    @Test func queryLongerThanCandidateFails() {
        #expect(FuzzyMatch.score(query: "abcdef", candidate: "abc") == nil)
    }

    @Test func caseIsIgnored() {
        #expect(FuzzyMatch.score(query: "NC", candidate: "New chat") != nil)
    }

    @Test func whitespaceInQueryIsIgnored() {
        #expect(FuzzyMatch.score(query: "n c", candidate: "New chat")?.matched == [0, 4])
    }

    @Test func wordStartsOutrankMidWordHits() {
        let initials = FuzzyMatch.score(query: "nc", candidate: "New chat")
        let midWord = FuzzyMatch.score(query: "nc", candidate: "unconnected")
        #expect((initials?.score ?? 0) > (midWord?.score ?? 0))
    }

    @Test func consecutiveRunOutranksScattered() {
        let run = FuzzyMatch.score(query: "cha", candidate: "chat")
        let scattered = FuzzyMatch.score(query: "cha", candidate: "copy hidden alias")
        #expect((run?.score ?? 0) > (scattered?.score ?? 0))
    }

    @Test func shorterCandidateWinsOnEqualShape() {
        let short = FuzzyMatch.score(query: "new", candidate: "new")
        let long = FuzzyMatch.score(query: "new", candidate: "new chat window layout")
        #expect((short?.score ?? 0) > (long?.score ?? 0))
    }

    @Test func matchedOffsetsAreStrictlyIncreasing() {
        let matched = FuzzyMatch.score(query: "ct", candidate: "copy transcript")?.matched ?? []
        #expect(matched.count == 2)
        #expect(matched[0] < matched[1])
    }

    @Test func hyphenStartsAWord() {
        let hyphen = FuzzyMatch.score(query: "g4", candidate: "grok-4.6")
        #expect(hyphen != nil)
    }
}
