import Testing
@testable import Grok

struct AppIdentityTests {
    @Test func bundleIDMatchesSpec() {
        #expect(AppIdentity.bundleID == "com.gireeshb.Grok")
    }

    @Test func disclaimerIsUnaffiliated() {
        #expect(AppIdentity.unaffiliatedDisclaimer.contains("Not affiliated with xAI"))
    }
}
