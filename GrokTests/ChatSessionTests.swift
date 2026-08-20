import Foundation
import SwiftData
import Testing
@testable import Grok

@MainActor
struct ChatSessionTests {
    @Test func persistUserBeforeHTTPThenAssistantCompletes() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["Hello", " world"])]

        var userPersistedAtRequest = false
        var assistantStreamingAtRequest = false
        env.http.onStream = { _ in
            let messages = env.conversation.messages.sorted { $0.createdAt < $1.createdAt }
            userPersistedAtRequest = messages.contains { $0.role == .user && $0.text == "Hello there" }
            assistantStreamingAtRequest = messages.contains { $0.role == .assistant && $0.status == .streaming }
        }

        await env.session.send(conversation: env.conversation, text: "Hello there", attachmentIDs: [])

        #expect(userPersistedAtRequest)
        #expect(assistantStreamingAtRequest)
        #expect(env.http.streamCalls.count == 1)
        let messages = env.conversation.messages.sorted { $0.createdAt < $1.createdAt }
        #expect(messages.count == 2)
        #expect(messages[0].role == .user)
        #expect(messages[0].text == "Hello there")
        #expect(messages[0].status == .complete)
        #expect(messages[1].role == .assistant)
        #expect(messages[1].status == .complete)
        #expect(messages[1].text == "Hello world")
        #expect(env.session.isStreaming == false)
        #expect(env.conversation.title == "Hello there")
    }

    @Test func secondSendWhileStreamingIsNoOp() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.hangStream = true

        let sendTask = Task {
            await env.session.send(conversation: env.conversation, text: "one", attachmentIDs: [])
        }
        try await waitUntil {
            env.session.isStreaming && env.conversation.messages.count == 2
        }
        let count = env.conversation.messages.count
        await env.session.send(conversation: env.conversation, text: "two", attachmentIDs: [])
        #expect(env.session.isStreaming)
        #expect(env.conversation.messages.count == count)
        env.session.stop()
        await sendTask.value
        #expect(env.session.isStreaming == false)
    }

    @Test func stopCancelsAssistantAndKeepsPartialText() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["partial"], completed: false)]
        env.http.hangStream = true

        let sendTask = Task {
            await env.session.send(conversation: env.conversation, text: "q", attachmentIDs: [])
        }
        try await waitUntil {
            env.conversation.messages.contains { $0.role == .assistant && $0.text.contains("partial") }
        }
        env.session.stop()
        await sendTask.value

        let assistant = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last
        )
        #expect(assistant.role == .assistant)
        #expect(assistant.status == .cancelled)
        #expect(assistant.text == "partial")
        #expect(env.session.isStreaming == false)
    }

    @Test func forbiddenMarksErrorAndDoesNotSignOut() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamError = HTTPStatusError(status: 403, headers: [:], body: Data())
        #expect(env.auth.isAuthenticated)

        await env.session.send(conversation: env.conversation, text: "hello", attachmentIDs: [])

        let assistant = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last
        )
        #expect(assistant.role == .assistant)
        #expect(assistant.status == .error)
        #expect(assistant.errorMessage?.localizedCaseInsensitiveContains("API key") == true)
        #expect(env.auth.isAuthenticated)
        #expect(env.auth.activeKind == .apiKey)
    }

    @Test func unauthorizedRetriesOnceThenCompletes() async throws {
        let env = try Env.oauthUnexpired()
        defer { env.cleanup() }
        env.http.streamBehaviors = [
            .statusError(HTTPStatusError(status: 401, headers: [:], body: Data())),
            .chunks([sseDeltas(["ok"])]),
        ]

        await env.session.send(conversation: env.conversation, text: "retry me", attachmentIDs: [])

        #expect(env.http.streamCalls.count == 2)
        let assistant = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last
        )
        #expect(assistant.status == .complete)
        #expect(assistant.text == "ok")
        #expect(env.auth.isAuthenticated)
        #expect(env.session.isStreaming == false)
    }

    @Test func searchDisabledOmitsToolsKey() async throws {
        let env = try Env.apiKey(searchEnabled: false)
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["x"])]

        await env.session.send(conversation: env.conversation, text: "hi", attachmentIDs: [])

        let obj = try jsonObject(try #require(env.http.streamCalls.first?.body))
        #expect(obj["tools"] == nil)
    }

    @Test func searchEnabledIncludesWebAndXSearch() async throws {
        let env = try Env.apiKey(searchEnabled: true)
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["x"])]

        await env.session.send(conversation: env.conversation, text: "news", attachmentIDs: [])

        let obj = try jsonObject(try #require(env.http.streamCalls.first?.body))
        let tools = try #require(obj["tools"] as? [[String: Any]])
        let types = tools.compactMap { $0["type"] as? String }
        #expect(types == ["web_search", "x_search"])
        #expect(!types.contains("function"))
    }

    @Test func retryAfterErrorAppendsNewAssistantLeavingErrorRow() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamError = HTTPStatusError(status: 403, headers: [:], body: Data())

        await env.session.send(conversation: env.conversation, text: "first", attachmentIDs: [])
        #expect(env.conversation.messages.count == 2)

        env.http.streamError = nil
        env.http.streamChunks = [sseDeltas(["recovered"])]
        await env.session.retry(conversation: env.conversation)

        let messages = env.conversation.messages.sorted { $0.createdAt < $1.createdAt }
        #expect(messages.count == 3)
        #expect(messages[0].role == .user)
        #expect(messages.filter { $0.role == .user }.count == 1)
        #expect(messages[1].role == .assistant)
        #expect(messages[1].status == .error)
        #expect(messages[2].role == .assistant)
        #expect(messages[2].status == .complete)
        #expect(messages[2].text == "recovered")
    }

    @Test func emptyToolSurfaceAddsNoClientFunctionTools() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["x"])]

        await env.session.send(conversation: env.conversation, text: "hi", attachmentIDs: [])

        let obj = try jsonObject(try #require(env.http.streamCalls.first?.body))
        #expect(obj["tools"] == nil)
        let input = try #require(obj["input"] as? [Any])
        #expect(!input.isEmpty)
    }
}

@MainActor
private struct Env {
    let container: ModelContainer
    let store: ConversationStore
    let files: AttachmentStore
    let tempRoot: URL
    let http: MockHTTP
    let auth: AuthService
    let session: ChatSession
    let conversation: Conversation

    static func apiKey(searchEnabled: Bool = false) throws -> Env {
        try Env(kind: .apiKey, searchEnabled: searchEnabled)
    }

    static func oauthUnexpired() throws -> Env {
        try Env(kind: .oauth, searchEnabled: false)
    }

    private enum Kind { case apiKey, oauth }

    private init(kind: Kind, searchEnabled: Bool) throws {
        let schema = Schema([Conversation.self, Message.self, Grok.Attachment.self])
        let configuration = ModelConfiguration(
            UUID().uuidString,
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        container = try ModelContainer(for: schema, configurations: configuration)
        store = ConversationStore(container: container)
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokChatSessionTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        files = AttachmentStore(root: tempRoot)
        http = MockHTTP()

        let secrets = MemorySecretStore()
        let now = Date(timeIntervalSince1970: 1_000_000)
        switch kind {
        case .apiKey:
            try secrets.set("apiKey", value: Data("xai-test-key".utf8))
            try secrets.set("activeKind", value: Data(AuthKind.apiKey.rawValue.utf8))
        case .oauth:
            let tokens = TokenSet(
                accessToken: "oauth-access",
                refreshToken: "oauth-refresh",
                expiresAt: now.addingTimeInterval(3600),
                tokenType: "Bearer",
                scopes: nil
            )
            try secrets.set("oauth.tokens", value: JSONEncoder().encode(tokens))
            try secrets.set("activeKind", value: Data(AuthKind.oauth.rawValue.utf8))
        }

        auth = AuthService(
            store: secrets,
            oauth: OAuthClient(http: http, clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        session = ChatSession(
            auth: auth,
            client: XAIClient(http: http),
            store: store,
            attachments: files,
            tools: []
        )
        conversation = try store.create(
            modelID: "grok-4.6",
            effort: .high,
            searchEnabled: searchEnabled
        )
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: tempRoot)
    }
}

private func sseDeltas(_ parts: [String], completed: Bool = true) -> Data {
    var text = ""
    for part in parts {
        text += "data: {\"type\":\"response.output_text.delta\",\"delta\":\"\(part)\"}\n\n"
    }
    if completed {
        text += "data: {\"type\":\"response.completed\"}\n\n"
    }
    return Data(text.utf8)
}

private func jsonObject(_ data: Data) throws -> [String: Any] {
    let obj = try JSONSerialization.jsonObject(with: data)
    return try #require(obj as? [String: Any])
}

@MainActor
private func waitUntil(timeout: TimeInterval = 1.5, _ condition: @MainActor () -> Bool) async throws {
    let deadline = Date().addingTimeInterval(timeout)
    while !condition() {
        if Date() > deadline {
            throw WaitTimeout()
        }
        try await Task.sleep(nanoseconds: 20_000_000)
    }
}

private struct WaitTimeout: Error {}
