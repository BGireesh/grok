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
        #expect(assistant.errorMessage == AuthError.notEntitledMessage)
        #expect(env.session.errorMessage == AuthError.notEntitledMessage)
        #expect(env.session.showsAPIKeyCTA)
        #expect(env.auth.isAuthenticated)
        #expect(env.auth.activeKind == .apiKey)
    }

    @Test func rateLimitedSurfacesRetryAfter() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamError = HTTPStatusError(
            status: 429,
            headers: ["Retry-After": "7"],
            body: Data()
        )
        env.http.onRequest = { _ in
            HTTPResponse(status: 429, headers: ["Retry-After": "7"], body: Data())
        }

        await env.session.send(conversation: env.conversation, text: "hello", attachmentIDs: [])

        let assistant = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last
        )
        #expect(assistant.role == .assistant)
        #expect(assistant.status == .error)
        #expect(assistant.errorMessage?.contains("7") == true)
    }

    @Test func unauthorizedRetriesOnceThenCompletes() async throws {
        let env = try Env.oauthUnexpired()
        defer { env.cleanup() }
        env.http.streamBehaviors = [
            .statusError(HTTPStatusError(status: 401, headers: [:], body: Data())),
            .chunks([sseDeltas(["ok"])]),
        ]
        var refreshCount = 0
        env.http.onRequest = { req in
            if req.url == OAuthConfig.tokenEndpoint {
                refreshCount += 1
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"access_token":"new-access","refresh_token":"r2","expires_in":3600,"token_type":"Bearer"}"#.utf8)
                )
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }

        await env.session.send(conversation: env.conversation, text: "retry me", attachmentIDs: [])

        #expect(refreshCount == 1)
        #expect(env.http.streamCalls.count == 2)
        #expect(env.http.streamCalls[0].headers["Authorization"] == "Bearer oauth-access")
        #expect(env.http.streamCalls[1].headers["Authorization"] == "Bearer new-access")
        let assistant = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last
        )
        #expect(assistant.status == .complete)
        #expect(assistant.text == "ok")
        #expect(env.auth.isAuthenticated)
        #expect(env.session.isStreaming == false)
    }

    @Test func unauthorizedAfterForcedRefreshSignsOut() async throws {
        let env = try Env.oauthUnexpired()
        defer { env.cleanup() }
        env.http.streamBehaviors = [
            .statusError(HTTPStatusError(status: 401, headers: [:], body: Data())),
            .statusError(HTTPStatusError(status: 401, headers: [:], body: Data())),
        ]
        env.http.onRequest = { req in
            if req.url == OAuthConfig.tokenEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"access_token":"new-access","refresh_token":"r2","expires_in":3600,"token_type":"Bearer"}"#.utf8)
                )
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }

        await env.session.send(conversation: env.conversation, text: "retry me", attachmentIDs: [])

        #expect(env.http.streamCalls.count == 2)
        #expect(env.http.streamCalls[1].headers["Authorization"] == "Bearer new-access")
        #expect(env.auth.isAuthenticated == false)
        let assistant = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last
        )
        #expect(assistant.status == .error)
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

    @Test func functionCallExecutesToolAndContinues() async throws {
        let schema = Data(#"{"type":"object"}"#.utf8)
        let fake = FakeToolSurface(
            tools: [ToolDefinition(name: "hubspot__search", description: "search", jsonSchema: schema)]
        )
        let env = try Env.apiKey(toolProvider: ArrayToolProvider([fake]))
        defer { env.cleanup() }
        let callSSE = """
        data: {"type":"response.output_item.added","item":{"type":"function_call","name":"hubspot__search","call_id":"c1","arguments":"{}"}}

        data: {"type":"response.completed"}

        """
        env.http.streamBehaviors = [
            .chunks([Data(callSSE.utf8)]),
            .chunks([sseDeltas(["done"])]),
        ]

        await env.session.send(conversation: env.conversation, text: "find acme", attachmentIDs: [])

        #expect(fake.calls == 1)
        #expect(env.http.streamCalls.count == 2)
        let second = try jsonObject(try #require(env.http.streamCalls.last?.body))
        let input = try #require(second["input"] as? [Any])
        let types = input.compactMap { ($0 as? [String: Any])?["type"] as? String }
        #expect(types.contains("function_call"))
        #expect(types.contains("function_call_output"))
        let assistant = try #require(env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last)
        #expect(assistant.text == "done")
        #expect(assistant.status == .complete)
    }

    @Test func imaginePersistsPromptWritesB64AndCompletes() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        let png = oneByOnePNG
        let b64 = png.base64EncodedString()
        var captured: HTTPRequest?
        env.http.onRequest = { request in
            captured = request
            let body = Data(#"{ "data": [ { "b64_json": "\#(b64)" } ] }"#.utf8)
            return HTTPResponse(status: 200, headers: [:], body: body)
        }

        await env.session.imagine(
            conversation: env.conversation,
            prompt: "a cat",
            options: ImagineOptions(aspectRatio: "16:9", count: 1, modelID: "grok-imagine-image")
        )

        let messages = env.conversation.messages.sorted { $0.createdAt < $1.createdAt }
        #expect(messages.count == 2)
        #expect(messages[0].role == .user)
        #expect(messages[0].text == "a cat")
        #expect(messages[0].status == .complete)
        #expect(messages[1].role == .assistant)
        #expect(messages[1].status == .complete)
        #expect(messages[1].text == "Generating image…")
        #expect(messages[1].generatedImages.count == 1)
        let generated = try #require(messages[1].generatedImages.first)
        #expect(generated.kind == .image)
        let file = env.files.root.appendingPathComponent(generated.relativePath)
        #expect(try Data(contentsOf: file) == png)
        #expect(env.session.isStreaming == false)
        #expect(env.conversation.title == "a cat")

        let request = try #require(captured)
        #expect(request.url.absoluteString == "https://api.x.ai/v1/images/generations")
        let body = try jsonObject(try #require(request.body))
        #expect(body["model"] as? String == "grok-imagine-image")
        #expect(body["prompt"] as? String == "a cat")
        #expect(body["n"] as? Int == 1)
        #expect(body["aspect_ratio"] as? String == "16:9")
        #expect(body["response_format"] as? String == "b64_json")
    }

    @Test func imagineFailureMarksAssistantError() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.onRequest = { _ in
            HTTPResponse(status: 403, headers: [:], body: Data())
        }

        await env.session.imagine(
            conversation: env.conversation,
            prompt: "a dog",
            options: ImagineOptions.default
        )

        let messages = env.conversation.messages.sorted { $0.createdAt < $1.createdAt }
        #expect(messages.count == 2)
        #expect(messages[0].role == .user)
        #expect(messages[1].role == .assistant)
        #expect(messages[1].status == .error)
        #expect(messages[1].errorMessage == AuthError.notEntitledMessage)
        #expect(env.session.errorMessage == AuthError.notEntitledMessage)
        #expect(env.session.showsAPIKeyCTA)
        #expect(messages[1].generatedImages.isEmpty)
        #expect(env.auth.isAuthenticated)
        #expect(env.session.isStreaming == false)
    }

    @Test func imagineUnauthorizedForceRefreshesUnexpiredToken() async throws {
        let env = try Env.oauthUnexpired()
        defer { env.cleanup() }
        let png = oneByOnePNG
        let b64 = png.base64EncodedString()
        var imageCalls = 0
        var refreshCount = 0
        env.http.onRequest = { req in
            if req.url == OAuthConfig.tokenEndpoint {
                refreshCount += 1
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"access_token":"new-access","refresh_token":"r2","expires_in":3600,"token_type":"Bearer"}"#.utf8)
                )
            }
            if req.url.absoluteString.hasSuffix("/images/generations") {
                imageCalls += 1
                if imageCalls == 1 {
                    return HTTPResponse(status: 401, headers: [:], body: Data())
                }
                let body = Data(#"{ "data": [ { "b64_json": "\#(b64)" } ] }"#.utf8)
                return HTTPResponse(status: 200, headers: [:], body: body)
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }

        await env.session.imagine(
            conversation: env.conversation,
            prompt: "a cat",
            options: ImagineOptions.default
        )

        #expect(refreshCount == 1)
        #expect(imageCalls == 2)
        let assistant = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.last
        )
        #expect(assistant.status == .complete)
        #expect(assistant.generatedImages.count == 1)
        #expect(env.auth.isAuthenticated)
    }

    @Test func retryAfterImagineErrorCallsImagesGenerationsNotResponses() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.onRequest = { _ in
            HTTPResponse(status: 403, headers: [:], body: Data())
        }

        await env.session.imagine(
            conversation: env.conversation,
            prompt: "a fox",
            options: ImagineOptions(aspectRatio: "9:16", count: 2, modelID: "grok-imagine-image")
        )
        #expect(env.conversation.messages.count == 2)
        #expect(env.http.streamCalls.isEmpty)

        let png = oneByOnePNG
        let b64 = png.base64EncodedString()
        var captured: HTTPRequest?
        env.http.onRequest = { request in
            captured = request
            let body = Data(#"{ "data": [ { "b64_json": "\#(b64)" } ] }"#.utf8)
            return HTTPResponse(status: 200, headers: [:], body: body)
        }
        env.http.streamChunks = [sseDeltas(["should-not-run"])]

        await env.session.retry(conversation: env.conversation)

        #expect(env.http.streamCalls.isEmpty)
        let request = try #require(captured)
        #expect(request.url.absoluteString == "https://api.x.ai/v1/images/generations")
        let body = try jsonObject(try #require(request.body))
        #expect(body["prompt"] as? String == "a fox")
        #expect(body["n"] as? Int == 2)
        #expect(body["aspect_ratio"] as? String == "9:16")
        #expect(body["model"] as? String == "grok-imagine-image")

        let messages = env.conversation.messages.sorted { $0.createdAt < $1.createdAt }
        #expect(messages.count == 3)
        #expect(messages.filter { $0.role == .user }.count == 1)
        #expect(messages[1].role == .assistant)
        #expect(messages[1].status == .error)
        #expect(messages[1].text == "Generating image…")
        #expect(messages[2].role == .assistant)
        #expect(messages[2].status == .complete)
        #expect(messages[2].text == "Generating image…")
        #expect(messages[2].generatedImages.count == 1)
        #expect(env.session.isStreaming == false)
    }

    @Test func sendAttachesJPEGAsImageDataURLNotPNG() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["ok"])]
        let bytes = Data("fake-jpeg".utf8)
        let id = try env.seedAttachment(
            filename: "shot.jpg",
            uti: "public.jpeg",
            kind: .image,
            data: bytes
        )

        await env.session.send(conversation: env.conversation, text: "see", attachmentIDs: [id])

        let user = try #require(
            env.conversation.messages.sorted { $0.createdAt < $1.createdAt }.first
        )
        #expect(user.attachments.map(\.id) == [id])
        #expect(user.attachments.first?.filename == "shot.jpg")

        let obj = try jsonObject(try #require(env.http.streamCalls.first?.body))
        let input = try #require(obj["input"] as? [[String: Any]])
        let content = try #require(input[0]["content"] as? [[String: Any]])
        let image = try #require(content.last)
        #expect(image["type"] as? String == "input_image")
        let url = try #require(image["image_url"] as? String)
        #expect(url.hasPrefix("data:image/jpeg;base64,"))
        #expect(!url.hasPrefix("data:image/png;base64,"))
        #expect(url.hasSuffix(bytes.base64EncodedString()))
    }

    @Test func sendIncludesTextFileAsExtraPart() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["ok"])]
        let id = try env.seedAttachment(
            filename: "notes.txt",
            uti: "public.plain-text",
            kind: .text,
            data: Data("hello".utf8)
        )

        await env.session.send(conversation: env.conversation, text: "read", attachmentIDs: [id])

        let obj = try jsonObject(try #require(env.http.streamCalls.first?.body))
        let input = try #require(obj["input"] as? [[String: Any]])
        let content = try #require(input[0]["content"] as? [[String: Any]])
        #expect(content.contains { part in
            part["type"] as? String == "input_text" && part["text"] as? String == "FILE: notes.txt\nhello"
        })
    }

    @Test func sendPDFWithoutExtractedTextUsesNote() async throws {
        let env = try Env.apiKey()
        defer { env.cleanup() }
        env.http.streamChunks = [sseDeltas(["ok"])]
        let id = try env.seedAttachment(
            filename: "name.pdf",
            uti: "com.adobe.pdf",
            kind: .pdf,
            data: Data("not-a-pdf".utf8)
        )

        await env.session.send(conversation: env.conversation, text: "see pdf", attachmentIDs: [id])

        let obj = try jsonObject(try #require(env.http.streamCalls.first?.body))
        let input = try #require(obj["input"] as? [[String: Any]])
        let content = try #require(input[0]["content"] as? [[String: Any]])
        #expect(content.contains { part in
            part["type"] as? String == "input_text"
                && part["text"] as? String == "Attached file: name.pdf (could not extract text)"
        })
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

    static func apiKey(searchEnabled: Bool = false, toolProvider: (any ToolProviding)? = nil) throws -> Env {
        try Env(kind: .apiKey, searchEnabled: searchEnabled, toolProvider: toolProvider)
    }

    static func oauthUnexpired() throws -> Env {
        try Env(kind: .oauth, searchEnabled: false)
    }

    private enum Kind { case apiKey, oauth }

    private init(kind: Kind, searchEnabled: Bool, toolProvider: (any ToolProviding)? = nil) throws {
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
            toolProvider: toolProvider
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

    func seedAttachment(
        filename: String,
        uti: String,
        kind: AttachmentKind,
        data: Data
    ) throws -> UUID {
        let id = UUID()
        let relative = try files.write(
            conversationID: conversation.id,
            id: id,
            filename: filename,
            data: data
        )
        let row = Grok.Attachment(
            id: id,
            filename: filename,
            uti: uti,
            byteSize: data.count,
            relativePath: relative,
            kindRaw: kind.rawValue
        )
        container.mainContext.insert(row)
        try container.mainContext.save()
        return id
    }
}

private let oneByOnePNG = Data([
    0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A,
    0x00, 0x00, 0x00, 0x0D, 0x49, 0x48, 0x44, 0x52,
    0x00, 0x00, 0x00, 0x01, 0x00, 0x00, 0x00, 0x01,
    0x08, 0x06, 0x00, 0x00, 0x00, 0x1F, 0x15, 0xC4,
    0x89, 0x00, 0x00, 0x00, 0x0A, 0x49, 0x44, 0x41,
    0x54, 0x78, 0x9C, 0x63, 0x00, 0x01, 0x00, 0x00,
    0x05, 0x00, 0x01, 0x0D, 0x0A, 0x2D, 0xB4, 0x00,
    0x00, 0x00, 0x00, 0x49, 0x45, 0x4E, 0x44, 0xAE,
    0x42, 0x60, 0x82,
])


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

private final class FakeToolSurface: ToolSurface, @unchecked Sendable {
    var tools: [ToolDefinition]
    var calls = 0

    init(tools: [ToolDefinition]) {
        self.tools = tools
    }

    func call(_ name: String, arguments: Data) async throws -> Data {
        calls += 1
        return Data(#"{"ok":true}"#.utf8)
    }
}
