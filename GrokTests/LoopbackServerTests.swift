import Testing
import Foundation
@testable import Grok

struct LoopbackServerTests {
    @Test func waitForCodeReturnsQueryCode() async throws {
        let server = LoopbackServer()
        let redirectURI = try server.start()
        _ = try await URLSession.shared.data(from: redirectURI.appending(queryItems: [
            URLQueryItem(name: "code", value: "abc"),
            URLQueryItem(name: "state", value: "st"),
        ]))
        let code = try await server.waitForCode(expectedState: "st")
        #expect(code == "abc")
    }

    @Test func waitForCodeTimesOutWhenNoRequest() async throws {
        let server = LoopbackServer()
        _ = try server.start()
        await #expect(throws: AuthError.timedOut) {
            try await server.waitForCode(expectedState: "st", timeout: 0.2)
        }
    }
}
