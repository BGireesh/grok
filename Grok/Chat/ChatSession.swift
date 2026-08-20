import Combine
import Foundation

@MainActor
final class ChatSession: ObservableObject {
    @Published private(set) var isStreaming = false
    @Published var activityChip: String?

    private let auth: AuthService
    private let client: XAIClient
    private let store: ConversationStore
    private let attachments: AttachmentStore
    private let tools: [any ToolSurface]
    private var inFlight: Task<Void, Never>?

    init(
        auth: AuthService,
        client: XAIClient,
        store: ConversationStore,
        attachments: AttachmentStore,
        tools: [any ToolSurface] = []
    ) {
        self.auth = auth
        self.client = client
        self.store = store
        self.attachments = attachments
        self.tools = tools
    }

    func send(conversation: Conversation, text: String, attachmentIDs: [UUID]) async {
        guard !isStreaming else { return }
        isStreaming = true
        activityChip = nil
        defer { finishStreaming() }

        do {
            try titleIfFirstUser(conversation, text: text)
            _ = try store.appendMessage(
                to: conversation,
                role: .user,
                text: text,
                status: .complete
            )
            _ = attachmentIDs
            let assistant = try store.appendMessage(
                to: conversation,
                role: .assistant,
                text: "",
                status: .streaming
            )
            await runTurn(conversation: conversation, assistant: assistant)
        } catch {
            // Persist failed before a turn could start.
        }
    }

    func stop() {
        inFlight?.cancel()
    }

    func retry(conversation: Conversation) async {
        guard !isStreaming else { return }
        isStreaming = true
        activityChip = nil
        defer { finishStreaming() }

        do {
            let assistant = try store.appendMessage(
                to: conversation,
                role: .assistant,
                text: "",
                status: .streaming
            )
            await runTurn(conversation: conversation, assistant: assistant)
        } catch {
            // Persist failed before a turn could start.
        }
    }

    private func runTurn(conversation: Conversation, assistant: Message) async {
        let task = Task { @MainActor in
            await self.performTurn(conversation: conversation, assistant: assistant)
        }
        inFlight = task
        await task.value
        inFlight = nil
    }

    private func performTurn(conversation: Conversation, assistant: Message) async {
        do {
            try Task.checkCancellation()
            let turns = buildTurns(from: conversation, excluding: assistant.id)
            let trimmed = ContextTrim.apply(turns, maxChars: 400_000)
            let body = try ResponsesBody.encode(
                model: conversation.modelID,
                effort: conversation.effort,
                searchEnabled: conversation.searchEnabled,
                turns: trimmed
            )
            // v1: ToolSurface is an extension point; client function tools are never encoded.
            _ = tools.isEmpty

            var bearer = try await auth.accessToken()
            do {
                try await consumeStream(
                    bearer: bearer,
                    body: body,
                    conversation: conversation,
                    assistant: assistant
                )
            } catch XAIError.unauthorized {
                try Task.checkCancellation()
                bearer = try await auth.accessToken()
                try await consumeStream(
                    bearer: bearer,
                    body: body,
                    conversation: conversation,
                    assistant: assistant
                )
            }
        } catch is CancellationError {
            persist(assistant, conversation: conversation, status: .cancelled, errorMessage: nil)
        } catch let error as XAIError {
            if case .unauthorized = error, auth.activeKind == .oauth {
                await auth.signOut()
            }
            persist(assistant, conversation: conversation, status: .error, errorMessage: mapError(error))
        } catch {
            if Task.isCancelled {
                persist(assistant, conversation: conversation, status: .cancelled, errorMessage: nil)
            } else {
                persist(
                    assistant,
                    conversation: conversation,
                    status: .error,
                    errorMessage: error.localizedDescription
                )
            }
        }
    }

    private func consumeStream(
        bearer: String,
        body: Data,
        conversation: Conversation,
        assistant: Message
    ) async throws {
        let events = StreamingEngine.consume(client.streamResponses(bearer: bearer, body: body))
        var sawCompleted = false
        var streamError: String?
        for try await event in events {
            try Task.checkCancellation()
            apply(event, to: assistant)
            switch event {
            case .completed:
                sawCompleted = true
            case .error(let message):
                streamError = message
            default:
                break
            }
            if sawCompleted || streamError != nil {
                break
            }
        }
        try Task.checkCancellation()
        if let streamError {
            persist(assistant, conversation: conversation, status: .error, errorMessage: streamError)
            return
        }
        if sawCompleted {
            persist(assistant, conversation: conversation, status: .complete, errorMessage: nil)
            return
        }
        persist(
            assistant,
            conversation: conversation,
            status: .error,
            errorMessage: "The response ended unexpectedly. Please retry."
        )
    }

    private func apply(_ event: StreamEvent, to assistant: Message) {
        switch event {
        case .reasoningDelta(let delta):
            assistant.reasoning = (assistant.reasoning ?? "") + delta
            if activityChip == nil {
                activityChip = "Thinking"
            }
        case .textDelta(let delta):
            assistant.text += delta
        case .searchStarted(let kind):
            activityChip = kind == "x" ? "Searching X" : "Searching the web"
        case .citations(let urls):
            assistant.citationsJSON = mergeCitations(assistant.citationsJSON, urls)
        case .encryptedReasoning(let data):
            assistant.encryptedReasoning = data
        case .completed, .error:
            break
        }
    }

    private func persist(
        _ assistant: Message,
        conversation: Conversation,
        status: MessageStatus,
        errorMessage: String?
    ) {
        assistant.status = status
        assistant.errorMessage = errorMessage
        conversation.updatedAt = Date()
        try? store.save()
    }

    private func finishStreaming() {
        isStreaming = false
        activityChip = nil
        inFlight = nil
    }

    private func titleIfFirstUser(_ conversation: Conversation, text: String) throws {
        let hasUser = conversation.messages.contains { $0.role == .user }
        guard !hasUser else { return }
        try store.rename(conversation, title: ConversationTitle.make(from: text))
    }

    private func buildTurns(from conversation: Conversation, excluding id: UUID) -> [ChatTurnInput] {
        conversation.messages
            .sorted { $0.createdAt < $1.createdAt }
            .filter { $0.id != id && $0.status != .streaming }
            .map { message in
                ChatTurnInput(
                    role: message.role,
                    text: message.text,
                    status: message.status,
                    imageDataURLs: imageDataURLs(for: message),
                    extraTextParts: [],
                    encryptedReasoning: message.encryptedReasoning
                )
            }
    }

    private func imageDataURLs(for message: Message) -> [String] {
        message.attachments.compactMap { attachment in
            guard attachment.kind == .image else { return nil }
            let url = attachments.root.appendingPathComponent(attachment.relativePath)
            guard let data = try? Data(contentsOf: url) else { return nil }
            return "data:image/png;base64,\(data.base64EncodedString())"
        }
    }

    private func mergeCitations(_ existing: Data?, _ urls: [String]) -> Data? {
        var all: [String] = []
        if let existing, let parsed = try? JSONSerialization.jsonObject(with: existing) as? [String] {
            all.append(contentsOf: parsed)
        }
        all.append(contentsOf: urls)
        return try? JSONSerialization.data(withJSONObject: all)
    }

    private func mapError(_ error: XAIError) -> String {
        switch error {
        case .notEntitled:
            return "This account isn't entitled to this model. Add an API key in Settings."
        case .unauthorized:
            return "Authentication failed. Please sign in again."
        case .rateLimited(let retryAfter):
            if let retryAfter {
                return "Rate limited. Retry after \(Int(retryAfter.rounded())) seconds."
            }
            return "Rate limited. Please retry."
        case .server(_, let message):
            return message
        case .transport(let message):
            return message
        case .emptyCatalog:
            return "No models are available."
        }
    }
}
