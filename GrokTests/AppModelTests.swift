import Foundation
import Testing
@testable import Grok

struct AppModelTests {
    @MainActor
    @Test func cancelKeepsWaitingUntilCurrentLoginFinishes() async throws {
        let model = makeModel()
        model.authenticateTapped()
        #expect(model.isWaitingForSignIn)

        try await waitUntil(timeout: 1) { model.isWaitingForSignIn }
        try await Task.sleep(nanoseconds: 50_000_000)

        model.cancelAuthenticate()
        #expect(model.isWaitingForSignIn)
        #expect(model.auth.isAuthenticated == false)

        model.authenticateTapped()
        #expect(model.isWaitingForSignIn)

        try await waitUntil(timeout: 2) { !model.isWaitingForSignIn }
        #expect(model.isWaitingForSignIn == false)
        #expect(model.auth.isAuthenticated == false)

        model.authenticateTapped()
        #expect(model.isWaitingForSignIn)
        model.cancelAuthenticate()
        try await waitUntil(timeout: 2) { !model.isWaitingForSignIn }
        #expect(model.auth.isAuthenticated == false)
    }
}

@MainActor
private func makeModel() -> AppModel {
    let http = MockHTTP()
    let oauth = OAuthClient(http: http)
    let auth = AuthService(
        store: MemorySecretStore(),
        oauth: oauth,
        clock: FixedClock(date: Date(timeIntervalSince1970: 1_000_000)),
        modelsValidator: { _ in }
    )
    return AppModel(auth: auth, oauth: oauth, openURL: { _ in })
}

@MainActor
private func waitUntil(timeout: TimeInterval, _ condition: @MainActor () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            throw AuthError.timedOut
        }
        try await Task.sleep(nanoseconds: 20_000_000)
    }
}
