import Combine
import Foundation
import UniformTypeIdentifiers

@MainActor
final class ChatSession: ObservableObject {
    @Published private(set) var isStreaming = false
    @Published var activityChip: String?
    @Published var errorMessage: String?
    @Published var showsAPIKeyCTA = false

    private let auth: AuthService
    private let client: XAIClient
    private let store: ConversationStore
    private let attachments: AttachmentStore
    private let toolProvider: any ToolProviding
    private var inFlight: Task<Void, Never>?

    init(
        auth: AuthService,
        client: XAIClient,
        store: ConversationStore,
        attachments: AttachmentStore,
        tools: [any ToolSurface] = [],
        toolProvider: (any ToolProviding)? = nil
    ) {
        self.auth = auth
        self.client = client
        self.store = store
        self.attachments = attachments
        self.toolProvider = toolProvider ?? ArrayToolProvider(tools)
    }

    func imagine(conversation: Conversation, prompt: String, options: ImagineOptions) async {
        guard !isStreaming else { return }
        isStreaming = true
        activityChip = nil
        clearBanner()
        defer { finishStreaming() }

        do {
            try titleIfFirstUser(conversation, text: prompt)
            _ = try store.appendMessage(
                to: conversation,
                role: .user,
                text: prompt,
                status: .complete
            )
            let assistant = try store.appendMessage(
                to: conversation,
                role: .assistant,
                text: ImagineTurn.placeholder,
                status: .streaming,
                encryptedReasoning: ImagineTurn.encode(options)
            )
            await runImagine(
                conversation: conversation,
                assistant: assistant,
                prompt: prompt,
                options: options
            )
        } catch {
            reportPersistFailure()
        }
    }

    func send(conversation: Conversation, text: String, attachmentIDs: [UUID]) async {
        guard !isStreaming else { return }
        isStreaming = true
        activityChip = nil
        clearBanner()
        defer { finishStreaming() }

        do {
            try titleIfFirstUser(conversation, text: text)
            let user = try store.appendMessage(
                to: conversation,
                role: .user,
                text: text,
                status: .complete
            )
            try bindAttachments(attachmentIDs, to: user)
            let assistant = try store.appendMessage(
                to: conversation,
                role: .assistant,
                text: "",
                status: .streaming
            )
            await runTurn(conversation: conversation, assistant: assistant)
        } catch {
            reportPersistFailure()
        }
    }

    func stop() {
        inFlight?.cancel()
    }

    func dismissBanner() {
        clearBanner()
    }

    func retry(conversation: Conversation) async {
        guard !isStreaming else { return }
        isStreaming = true
        activityChip = nil
        clearBanner()
        defer { finishStreaming() }

        do {
            let ordered = conversation.messages.sorted { $0.createdAt < $1.createdAt }
            if let last = ordered.last, last.status == .error, ImagineTurn.isAssistant(last) {
                let prompt = ordered.last(where: { $0.role == .user })?.text ?? ""
                let options = ImagineTurn.decode(last.encryptedReasoning) ?? .default
                let assistant = try store.appendMessage(
                    to: conversation,
                    role: .assistant,
                    text: ImagineTurn.placeholder,
                    status: .streaming,
                    encryptedReasoning: ImagineTurn.encode(options)
                )
                await runImagine(
                    conversation: conversation,
                    assistant: assistant,
                    prompt: prompt,
                    options: options
                )
                return
            }
            let assistant = try store.appendMessage(
                to: conversation,
                role: .assistant,
                text: "",
                status: .streaming
            )
            await runTurn(conversation: conversation, assistant: assistant)
        } catch {
            reportPersistFailure()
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

    private func runImagine(
        conversation: Conversation,
        assistant: Message,
        prompt: String,
        options: ImagineOptions
    ) async {
        let task = Task { @MainActor in
            await self.performImagine(
                conversation: conversation,
                assistant: assistant,
                prompt: prompt,
                options: options
            )
        }
        inFlight = task
        await task.value
        inFlight = nil
    }

    private func performImagine(
        conversation: Conversation,
        assistant: Message,
        prompt: String,
        options: ImagineOptions
    ) async {
        do {
            try Task.checkCancellation()
            let n = min(4, max(1, options.count))
            let aspect = ImagineOptions.aspectRatios.contains(options.aspectRatio)
                ? options.aspectRatio
                : "1:1"
            let trimmedModel = options.modelID.trimmingCharacters(in: .whitespacesAndNewlines)
            let modelID = trimmedModel.isEmpty ? ModelCatalog.fallbackImagine : trimmedModel
            let body = try ImageBody.encode(
                model: modelID,
                prompt: prompt,
                n: n,
                aspectRatio: aspect
            )

            let response = try await withUnauthorizedRetry { bearer in
                try await client.generateImages(bearer: bearer, body: body)
            }

            try Task.checkCancellation()
            let refs = try ImageBody.parse(response)
            var wroteAny = false
            for (index, ref) in refs.enumerated() {
                try Task.checkCancellation()
                let data: Data
                if let b64 = ref.b64JSON, let decoded = Data(base64Encoded: b64) {
                    data = decoded
                } else if let urlString = ref.url, let url = URL(string: urlString) {
                    data = try await client.download(url)
                } else {
                    continue
                }
                let id = UUID()
                let filename = "imagine-\(index + 1).png"
                let relative = try attachments.write(
                    conversationID: conversation.id,
                    id: id,
                    filename: filename,
                    data: data
                )
                let row = Attachment(
                    id: id,
                    filename: filename,
                    uti: UTType.png.identifier,
                    byteSize: data.count,
                    relativePath: relative,
                    kindRaw: AttachmentKind.image.rawValue
                )
                assistant.generatedImages.append(row)
                wroteAny = true
            }
            if wroteAny {
                persist(assistant, conversation: conversation, status: .complete, messageError: nil)
            } else {
                persist(
                    assistant,
                    conversation: conversation,
                    status: .error,
                    messageError: "No images were generated."
                )
            }
        } catch is CancellationError {
            persist(assistant, conversation: conversation, status: .cancelled, messageError: nil)
        } catch let error as XAIError {
            await handleXAIError(error, assistant: assistant, conversation: conversation)
        } catch {
            if Task.isCancelled {
                persist(assistant, conversation: conversation, status: .cancelled, messageError: nil)
            } else {
                persist(
                    assistant,
                    conversation: conversation,
                    status: .error,
                    messageError: error.localizedDescription
                )
            }
        }
    }

    private func bindAttachments(_ ids: [UUID], to message: Message) throws {
        guard !ids.isEmpty else { return }
        let rows = try store.attachments(ids: ids)
        for row in rows {
            message.attachments.append(row)
        }
        try store.save()
    }

    private func performTurn(conversation: Conversation, assistant: Message) async {
        do {
            try Task.checkCancellation()
            let turns = buildTurns(from: conversation, excluding: assistant.id)
            let trimmed = ContextTrim.apply(turns, maxChars: 400_000)
            let functions = toolProvider.definitions()
            var extraInput: [Any] = []
            var round = 0
            while round < 8 {
                round += 1
                let body = try ResponsesBody.encode(
                    model: conversation.modelID,
                    effort: conversation.effort,
                    searchEnabled: conversation.searchEnabled,
                    turns: trimmed,
                    functionTools: functions,
                    extraInput: extraInput
                )
                let outcome = try await withUnauthorizedRetry { bearer in
                    try await consumeStream(
                        bearer: bearer,
                        body: body,
                        conversation: conversation,
                        assistant: assistant
                    )
                }
                switch outcome {
                case .completed, .failed:
                    return
                case .functionCalls(let calls):
                    extraInput.append(contentsOf: try await executeTools(calls))
                }
            }
            persist(
                assistant,
                conversation: conversation,
                status: .error,
                messageError: "Tool loop exceeded 8 rounds."
            )
        } catch is CancellationError {
            persist(assistant, conversation: conversation, status: .cancelled, messageError: nil)
        } catch let error as XAIError {
            await handleXAIError(error, assistant: assistant, conversation: conversation)
        } catch {
            if Task.isCancelled {
                persist(assistant, conversation: conversation, status: .cancelled, messageError: nil)
            } else {
                persist(
                    assistant,
                    conversation: conversation,
                    status: .error,
                    messageError: error.localizedDescription
                )
            }
        }
    }

    private func withUnauthorizedRetry<T>(
        _ work: (String) async throws -> T
    ) async throws -> T {
        let first = try await auth.accessToken()
        do {
            return try await work(first)
        } catch XAIError.unauthorized {
            try Task.checkCancellation()
            guard auth.activeKind == .oauth else { throw XAIError.unauthorized }
            let refreshed = try await auth.accessToken(forceRefresh: true)
            return try await work(refreshed)
        }
    }

    private func handleXAIError(
        _ error: XAIError,
        assistant: Message,
        conversation: Conversation
    ) async {
        if case .unauthorized = error, auth.activeKind == .oauth {
            await auth.signOut()
        }
        if case .notEntitled = error {
            errorMessage = AuthError.notEntitledMessage
            showsAPIKeyCTA = true
        }
        persist(assistant, conversation: conversation, status: .error, messageError: mapError(error))
    }

    private enum StreamOutcome {
        case completed
        case failed
        case functionCalls([PendingToolCall])
    }

    private struct PendingToolCall {
        var name: String
        var callId: String
        var arguments: String
    }

    private func consumeStream(
        bearer: String,
        body: Data,
        conversation: Conversation,
        assistant: Message
    ) async throws -> StreamOutcome {
        let events = StreamingEngine.consume(client.streamResponses(bearer: bearer, body: body))
        var sawCompleted = false
        var streamError: String?
        var calls: [PendingToolCall] = []
        for try await event in events {
            try Task.checkCancellation()
            apply(event, to: assistant)
            switch event {
            case .completed:
                sawCompleted = true
            case .error(let message):
                streamError = message
            case .functionCall(let name, let callId, let arguments):
                calls.append(PendingToolCall(name: name, callId: callId, arguments: arguments))
            default:
                break
            }
            if sawCompleted || streamError != nil {
                break
            }
        }
        try Task.checkCancellation()
        if let streamError {
            persist(assistant, conversation: conversation, status: .error, messageError: streamError)
            return .failed
        }
        if !calls.isEmpty {
            return .functionCalls(calls)
        }
        if sawCompleted {
            persist(assistant, conversation: conversation, status: .complete, messageError: nil)
            return .completed
        }
        persist(
            assistant,
            conversation: conversation,
            status: .error,
            messageError: "The response ended unexpectedly. Please retry."
        )
        return .failed
    }

    private func executeTools(_ calls: [PendingToolCall]) async throws -> [Any] {
        var extra: [Any] = []
        for call in calls {
            activityChip = "Using \(call.name)"
            extra.append([
                "type": "function_call",
                "call_id": call.callId,
                "name": call.name,
                "arguments": call.arguments,
            ] as [String: Any])
            let output: String
            do {
                let data = try await toolProvider.call(call.name, arguments: Data(call.arguments.utf8))
                output = String(data: data, encoding: .utf8) ?? "{}"
            } catch {
                let escaped = error.localizedDescription
                    .replacingOccurrences(of: "\\", with: "\\\\")
                    .replacingOccurrences(of: "\"", with: "\\\"")
                output = "{\"error\":\"\(escaped)\"}"
            }
            extra.append([
                "type": "function_call_output",
                "call_id": call.callId,
                "output": output,
            ] as [String: Any])
        }
        activityChip = nil
        return extra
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
        case .functionCall(let name, _, _):
            activityChip = "Using \(name)"
        case .completed, .error:
            break
        }
    }

    private func persist(
        _ assistant: Message,
        conversation: Conversation,
        status: MessageStatus,
        messageError: String?
    ) {
        assistant.status = status
        assistant.errorMessage = messageError
        conversation.updatedAt = Date()
        do {
            try store.save()
        } catch {
            reportPersistFailure()
        }
    }

    private func clearBanner() {
        errorMessage = nil
        showsAPIKeyCTA = false
    }

    private func reportPersistFailure() {
        if errorMessage == nil {
            errorMessage = "Could not save this chat."
        }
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
                    extraTextParts: extraTextParts(for: message),
                    encryptedReasoning: ImagineTurn.isAssistant(message) ? nil : message.encryptedReasoning
                )
            }
    }

    private func imageDataURLs(for message: Message) -> [String] {
        message.attachments.compactMap { attachment in
            guard attachment.kind == .image else { return nil }
            let url = attachments.root.appendingPathComponent(attachment.relativePath)
            guard let data = try? Data(contentsOf: url) else { return nil }
            let mime = AttachmentPrep.mimeType(uti: attachment.uti, filename: attachment.filename)
            return "data:\(mime);base64,\(data.base64EncodedString())"
        }
    }

    private func extraTextParts(for message: Message) -> [String] {
        message.attachments.compactMap { attachment in
            switch attachment.kind {
            case .text:
                let url = attachments.root.appendingPathComponent(attachment.relativePath)
                let contents: String
                if let data = try? Data(contentsOf: url) {
                    contents = String(data: data, encoding: .utf8)
                        ?? String(data: data, encoding: .isoLatin1)
                        ?? ""
                } else {
                    contents = ""
                }
                return "FILE: \(attachment.filename)\n\(contents)"
            case .pdf:
                let url = attachments.root.appendingPathComponent(attachment.relativePath)
                if let data = try? Data(contentsOf: url),
                   let extracted = AttachmentPrep.extractPDFText(from: data)
                {
                    return extracted
                }
                return "Attached file: \(attachment.filename) (could not extract text)"
            case .image, .other:
                return nil
            }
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
            return AuthError.notEntitledMessage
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
