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

    @MainActor
    @Test func signOutCancelsInFlightLogin() async throws {
        let model = makeModel()
        model.authenticateTapped()
        #expect(model.isWaitingForSignIn)
        await model.signOut()
        #expect(model.isWaitingForSignIn == false)
        #expect(model.auth.isAuthenticated == false)
        #expect(model.showingDeviceCodeSheet == false)
    }

    @MainActor
    @Test func signOutStopsStreaming() async throws {
        let http = MockHTTP()
        http.hangStream = true
        http.streamChunks = [
            Data("data: {\"type\":\"response.output_text.delta\",\"delta\":\"partial\"}\n\n".utf8)
        ]
        let model = makeModel(http: http)
        try await model.submitAPIKey("xai-test")
        model.createChat()
        let conversations = try model.store.allNewestFirst()
        let conversation = try #require(conversations.first)
        let sendTask = Task {
            await model.chatSession.send(conversation: conversation, text: "hi", attachmentIDs: [])
        }
        try await waitUntil(timeout: 2) {
            model.chatSession.isStreaming
                && conversation.messages.contains { $0.role == .assistant && $0.text.contains("partial") }
        }
        await model.signOut()
        await sendTask.value
        #expect(model.chatSession.isStreaming == false)
        #expect(model.auth.isAuthenticated == false)
    }

    @MainActor
    @Test func loopbackTimeoutFallsBackToDeviceCode() async throws {
        let http = MockHTTP()
        http.onRequest = { req in
            if req.url == OAuthConfig.deviceEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"device_code":"dc","user_code":"WDJB-MJHT","verification_uri":"https://example.invalid/device","interval":1,"expires_in":30}"#.utf8)
                )
            }
            if req.url == OAuthConfig.tokenEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"access_token":"device-access","refresh_token":"device-refresh","expires_in":3600,"token_type":"Bearer"}"#.utf8)
                )
            }
            if req.url == OAuthConfig.userInfoEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"email":"ada@example.com","name":"Ada"}"#.utf8)
                )
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }
        let model = makeModel(http: http)
        model.loopbackCodeTimeout = 0.15
        model.authenticateTapped()
        try await waitUntil(timeout: 12) { model.auth.isAuthenticated }
        #expect(model.auth.isAuthenticated)
        #expect(model.auth.activeKind == .oauth)
        #expect(model.auth.userEmail == "ada@example.com")
        #expect(model.isWaitingForSignIn == false)
    }
}

@MainActor
private func makeModel(http: MockHTTP = MockHTTP()) -> AppModel {
    let oauth = OAuthClient(http: http)
    let auth = AuthService(
        store: MemorySecretStore(),
        oauth: oauth,
        clock: FixedClock(date: Date(timeIntervalSince1970: 1_000_000)),
        modelsValidator: { _ in }
    )
    return AppModel(auth: auth, oauth: oauth, openURL: { _ in }, http: http)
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
