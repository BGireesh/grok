import AppKit
import Combine
import Foundation
import Security
import SwiftData

@MainActor
final class AppModel: ObservableObject {
    let auth: AuthService
    let container: ModelContainer
    let store: ConversationStore
    let attachments: AttachmentStore
    let client: XAIClient
    let chatSession: ChatSession
    let catalogCache: ModelCatalogCache

    @Published var selectedConversationID: UUID?
    @Published private(set) var catalog: [ModelInfo] = ModelCatalog.fallbackChat.map {
        ModelInfo(id: $0, kind: .chat)
    }
    @Published var isWaitingForSignIn = false
    @Published var showingDeviceCodeSheet = false
    @Published var deviceUserCode: String?
    @Published var deviceVerificationURL: URL?
    @Published var errorMessage: String?

    private let oauth: OAuthClient
    private let openURL: @Sendable (URL) -> Void
    private var authCancellable: AnyCancellable?
    private var chatCancellable: AnyCancellable?
    private var loginTask: Task<Void, Never>?
    private var loginGeneration = 0
    private var loopbackServer: LoopbackServer?
    private var catalogTask: Task<Void, Never>?

    convenience init(
        auth: AuthService,
        oauth: OAuthClient,
        openURL: @escaping @Sendable (URL) -> Void
    ) {
        self.init(
            auth: auth,
            oauth: oauth,
            openURL: openURL,
            container: Self.makeInMemoryContainer(),
            attachments: AttachmentStore(
                root: FileManager.default.temporaryDirectory
                    .appendingPathComponent("GrokAppModel-\(UUID().uuidString)", isDirectory: true)
            ),
            http: URLSessionHTTP(),
            catalogDirectory: FileManager.default.temporaryDirectory
                .appendingPathComponent("GrokCatalog-\(UUID().uuidString)", isDirectory: true)
        )
    }

    init(
        auth: AuthService,
        oauth: OAuthClient,
        openURL: @escaping @Sendable (URL) -> Void,
        container: ModelContainer,
        attachments: AttachmentStore,
        http: any HTTPPerforming,
        catalogDirectory: URL = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokCatalog-\(UUID().uuidString)", isDirectory: true)
    ) {
        self.auth = auth
        self.oauth = oauth
        self.openURL = openURL
        self.container = container
        self.attachments = attachments
        let store = ConversationStore(container: container)
        let client = XAIClient(http: http)
        let chatSession = ChatSession(
            auth: auth,
            client: client,
            store: store,
            attachments: attachments
        )
        self.store = store
        self.client = client
        self.chatSession = chatSession
        self.catalogCache = ModelCatalogCache(directory: catalogDirectory)
        authCancellable = auth.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        chatCancellable = chatSession.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        if auth.isAuthenticated {
            refreshCatalog()
        }
    }

    static func live() -> AppModel {
        let http = URLSessionHTTP()
        let clock = SystemClock()
        let oauth = OAuthClient(http: http, clock: clock)
        let auth = AuthService(
            store: KeychainSecretStore(),
            oauth: oauth,
            clock: clock,
            modelsValidator: { key in
                try await validateAPIKey(key, http: http)
            }
        )
        return AppModel(
            auth: auth,
            oauth: oauth,
            openURL: { url in
                Task { @MainActor in
                    NSWorkspace.shared.open(url)
                }
            },
            container: makeOnDiskContainer(),
            attachments: AttachmentStore(),
            http: http,
            catalogDirectory: ModelCatalogCache.applicationSupportDirectory
        )
    }

    func createChat() {
        do {
            let conversation = try store.create()
            selectedConversationID = conversation.id
        } catch {
            errorMessage = "Could not create a chat."
        }
    }

    func refreshCatalog() {
        catalogTask?.cancel()
        catalogTask = Task { await self.performCatalogRefresh() }
    }

    private func performCatalogRefresh() async {
        do {
            try Task.checkCancellation()
            let bearer = try await auth.accessToken()
            try Task.checkCancellation()
            let models = await catalogCache.refresh(using: client, bearer: bearer, now: Date())
            guard !Task.isCancelled else { return }
            catalog = models
        } catch {
            guard !Task.isCancelled else { return }
            catalog = await catalogCache.snapshot()
        }
    }

    func authenticateTapped() {
        guard !isWaitingForSignIn else { return }
        errorMessage = nil
        isWaitingForSignIn = true
        loginGeneration += 1
        let generation = loginGeneration
        loginTask = Task { await performAuthentication(generation: generation) }
    }

    func cancelAuthenticate() {
        loginTask?.cancel()
        loopbackServer?.cancel()
        showingDeviceCodeSheet = false
        deviceUserCode = nil
        deviceVerificationURL = nil
        errorMessage = nil
        // Keep `loginTask` and `isWaitingForSignIn` until this generation's
        // `performAuthentication` finishes so a retry cannot overlap it.
    }

    func submitAPIKey(_ key: String) async throws {
        errorMessage = nil
        try await auth.signInWithAPIKey(key)
        refreshCatalog()
    }

    func signOut() async {
        await auth.signOut()
    }

    func openDeviceVerificationURL() {
        guard let deviceVerificationURL else { return }
        openURL(deviceVerificationURL)
    }

    private func performAuthentication(generation: Int) async {
        defer { finishLogin(generation) }
        do {
            try Task.checkCancellation()
            guard isCurrentLogin(generation) else { return }
            let tokens = try await tokensFromOAuth(generation: generation, includeAPIAccess: true)
            try Task.checkCancellation()
            guard isCurrentLogin(generation) else { return }
            try await auth.completeOAuth(tokens: tokens)
            guard isCurrentLogin(generation) else { return }
            showingDeviceCodeSheet = false
            deviceUserCode = nil
            deviceVerificationURL = nil
            errorMessage = nil
            refreshCatalog()
        } catch is CancellationError {
            if isCurrentLogin(generation) {
                errorMessage = nil
            }
        } catch AuthError.cancelled {
            if isCurrentLogin(generation) {
                errorMessage = nil
            }
        } catch {
            if isCurrentLogin(generation) {
                present(error)
            }
        }
    }

    private func finishLogin(_ generation: Int) {
        guard isCurrentLogin(generation) else { return }
        loginTask = nil
        loopbackServer?.cancel()
        loopbackServer = nil
        isWaitingForSignIn = false
        showingDeviceCodeSheet = false
        deviceUserCode = nil
        deviceVerificationURL = nil
    }

    private func isCurrentLogin(_ generation: Int) -> Bool {
        loginGeneration == generation
    }

    private func tokensFromOAuth(generation: Int, includeAPIAccess: Bool) async throws -> TokenSet {
        try Task.checkCancellation()
        guard isCurrentLogin(generation) else { throw CancellationError() }
        let scopes = OAuthConfig.tokenRequestScopes(includeAPIAccess: includeAPIAccess)
        loopbackServer?.cancel()
        let server = LoopbackServer()
        loopbackServer = server
        let login = makeBrowserLogin(server: server, scopes: scopes)
        do {
            return try await login.run()
        } catch {
            try Task.checkCancellation()
            guard isCurrentLogin(generation) else { throw CancellationError() }
            if isLoopbackBindFailure(error) {
                return try await tokensFromDeviceCode(
                    generation: generation,
                    scopes: scopes,
                    allowScopeRetry: includeAPIAccess
                )
            }
            if includeAPIAccess, isScopeFailure(error) {
                return try await tokensFromOAuth(generation: generation, includeAPIAccess: false)
            }
            throw error
        }
    }

    private func tokensFromDeviceCode(
        generation: Int,
        scopes: String,
        allowScopeRetry: Bool
    ) async throws -> TokenSet {
        try Task.checkCancellation()
        guard isCurrentLogin(generation) else { throw CancellationError() }
        let device: DeviceCode
        do {
            device = try await oauth.requestDeviceCode(scopes: scopes)
        } catch {
            try Task.checkCancellation()
            if allowScopeRetry, isScopeFailure(error) {
                return try await tokensFromDeviceCode(
                    generation: generation,
                    scopes: OAuthConfig.tokenRequestScopes(includeAPIAccess: false),
                    allowScopeRetry: false
                )
            }
            throw error
        }

        guard isCurrentLogin(generation) else { throw CancellationError() }
        deviceUserCode = device.userCode
        deviceVerificationURL = device.verificationURL
        showingDeviceCodeSheet = true
        openURL(device.verificationURL)

        let deadline = Date().addingTimeInterval(max(device.expiresIn, 1))
        let interval = max(device.interval, 1)
        while Date() < deadline {
            try Task.checkCancellation()
            if let tokens = try await oauth.pollDevice(deviceCode: device.deviceCode) {
                return tokens
            }
            try await Task.sleep(nanoseconds: UInt64(interval * 1_000_000_000))
        }
        throw AuthError.timedOut
    }

    private func makeBrowserLogin(server: LoopbackServer, scopes: String) -> BrowserOAuthLogin {
        let stateBox = StringBox()
        return BrowserOAuthLogin(
            makePKCE: {
                PKCE.generate(entropy: randomBytes(48))
            },
            makeState: {
                let value = randomToken()
                stateBox.value = value
                return value
            },
            makeNonce: { randomToken() },
            startLoopback: {
                let uri = try server.start()
                return (uri, {
                    try await server.waitForCode(expectedState: stateBox.value)
                })
            },
            openURL: openURL,
            oauth: oauth,
            scopes: scopes
        )
    }

    private func present(_ error: Error) {
        if let authError = error as? AuthError {
            switch authError {
            case .cancelled:
                errorMessage = nil
            case .timedOut:
                errorMessage = "Sign-in timed out."
            case .invalidAPIKey:
                errorMessage = "That API key was rejected."
            case .stateMismatch, .missingCode:
                errorMessage = "Sign-in could not be verified. Try again."
            case .tokenExchange:
                errorMessage = "Could not complete sign-in."
            case .transport:
                errorMessage = "Network error during sign-in."
            case .signedOut:
                errorMessage = "Signed out."
            case .notEntitled:
                errorMessage = "Sign-in worked, but this account cannot use the API this way. Use an API key from console.x.ai."
            }
        } else {
            errorMessage = "Sign-in failed."
        }
    }
}

private func validateAPIKey(_ key: String, http: any HTTPPerforming) async throws {
    let response: HTTPResponse
    do {
        response = try await http.perform(
            HTTPRequest(
                method: "GET",
                url: URL(string: "https://api.x.ai/v1/models")!,
                headers: [
                    "Authorization": "Bearer \(key)",
                    "Accept": "application/json",
                ],
                body: nil
            )
        )
    } catch let error as AuthError {
        throw error
    } catch {
        throw AuthError.transport(error.localizedDescription)
    }
    if response.status == 401 {
        throw AuthError.invalidAPIKey
    }
    guard (200..<300).contains(response.status) else {
        throw AuthError.transport("models http \(response.status)")
    }
}

private func isLoopbackBindFailure(_ error: Error) -> Bool {
    guard case AuthError.transport(let message) = error else { return false }
    return message.localizedCaseInsensitiveContains("loopback")
}

private func isScopeFailure(_ error: Error) -> Bool {
    guard case AuthError.tokenExchange(let message) = error else { return false }
    return message.localizedCaseInsensitiveContains("invalid_scope")
}

private final class StringBox: @unchecked Sendable {
    private let lock = NSLock()
    private var storage = ""

    var value: String {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storage = newValue
        }
    }
}

private func randomBytes(_ count: Int) -> [UInt8] {
    var bytes = [UInt8](repeating: 0, count: count)
    let status = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
    if status != errSecSuccess {
        for index in bytes.indices {
            bytes[index] = UInt8.random(in: 0...255)
        }
    }
    return bytes
}

private func randomToken() -> String {
    Data(randomBytes(32))
        .base64EncodedString()
        .replacingOccurrences(of: "+", with: "-")
        .replacingOccurrences(of: "/", with: "_")
        .replacingOccurrences(of: "=", with: "")
}

extension AppModel {
    fileprivate static func makeInMemoryContainer() -> ModelContainer {
        let schema = Schema([Conversation.self, Message.self, Attachment.self])
        let configuration = ModelConfiguration(
            UUID().uuidString,
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("In-memory Grok store failed: \(error)")
        }
    }

    fileprivate static func makeOnDiskContainer() -> ModelContainer {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Grok", isDirectory: true)
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        } catch {
            fatalError("Could not create Application Support/Grok: \(error)")
        }
        let url = directory.appendingPathComponent("Grok.store")
        let schema = Schema([Conversation.self, Message.self, Attachment.self])
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        do {
            return try ModelContainer(for: schema, configurations: configuration)
        } catch {
            fatalError("Unable to open Application Support/Grok/Grok.store: \(error)")
        }
    }
}
