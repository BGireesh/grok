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
    let connectors: ConnectorManager

    @Published var selectedConversationID: UUID?
    @Published private(set) var catalog: [ModelInfo] = ModelCatalog.fallbackChat.map {
        ModelInfo(id: $0, kind: .chat)
    }
    @Published var isWaitingForSignIn = false
    @Published var showingDeviceCodeSheet = false
    @Published var deviceUserCode: String?
    @Published var deviceVerificationURL: URL?
    @Published var errorMessage: String?
    @Published var showsAPIKeyCTA = false
    @Published var persistenceError: String?
    @Published var showingMarketplace = false

    // MARK: Keyboard-first UI state

    /// Only one overlay is ever live, so ⎋ always has one unambiguous meaning.
    @Published var overlay: OverlayKind?
    @Published var focusRegion: FocusRegion = .composer
    @Published var sidebarVisible = true
    @Published var digests: [ConversationDigest] = []
    @Published var toast: ToastMessage?
    @Published var findActive = false
    @Published var findQuery = ""

    /// One-shot instructions to whichever view owns the relevant focus.
    let signals = PassthroughSubject<UISignal, Never>()
    var toastTask: Task<Void, Never>?

    var loopbackCodeTimeout: TimeInterval = 300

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
        openURL: @escaping @Sendable (URL) -> Void,
        http: any HTTPPerforming = URLSessionHTTP()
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
            http: http,
            catalogDirectory: FileManager.default.temporaryDirectory
                .appendingPathComponent("GrokCatalog-\(UUID().uuidString)", isDirectory: true),
            secrets: MemorySecretStore()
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
            .appendingPathComponent("GrokCatalog-\(UUID().uuidString)", isDirectory: true),
        secrets: any SecretStore
    ) {
        self.auth = auth
        self.oauth = oauth
        self.openURL = openURL
        self.container = container
        self.attachments = attachments
        let store = ConversationStore(container: container)
        let client = XAIClient(http: http)
        let connectors = ConnectorManager(
            http: http,
            secrets: secrets,
            openURL: openURL
        )
        let chatSession = ChatSession(
            auth: auth,
            client: client,
            store: store,
            attachments: attachments,
            toolProvider: connectors
        )
        self.store = store
        self.client = client
        self.chatSession = chatSession
        self.catalogCache = ModelCatalogCache(directory: catalogDirectory)
        self.connectors = connectors
        authCancellable = auth.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        chatCancellable = chatSession.objectWillChange.sink { [weak self] _ in
            self?.objectWillChange.send()
        }
        if auth.isAuthenticated {
            refreshCatalog()
            let authService = auth
            Task { @MainActor in
                await authService.refreshProfile()
            }
        }
    }

    static func live() -> AppModel {
        let http = URLSessionHTTP()
        let clock = SystemClock()
        let oauth = OAuthClient(http: http, clock: clock)
        let secrets = KeychainSecretStore()
        let auth = AuthService(
            store: secrets,
            oauth: oauth,
            clock: clock,
            modelsValidator: { key in
                try await validateAPIKey(key, http: http)
            },
            // Launch must not block on the Keychain: a prompt here would stall
            // window creation. `AppModel.start()` reads it once a window exists.
            restoresOnInit: false
        )
        let (container, persistenceError) = loadLiveContainer()
        let model = AppModel(
            auth: auth,
            oauth: oauth,
            openURL: { url in
                Task { @MainActor in
                    NSWorkspace.shared.open(url)
                }
            },
            container: container,
            attachments: AttachmentStore(),
            http: http,
            catalogDirectory: ModelCatalogCache.applicationSupportDirectory,
            secrets: secrets
        )
        model.persistenceError = persistenceError
        return model
    }

    /// Runs once after the first window appears.
    func start() async {
        await auth.restore()
        guard auth.isAuthenticated else { return }
        refreshCatalog()
        await auth.refreshProfile()
    }

    func createChat() {
        do {
            let conversation = try store.create()
            selectedConversationID = conversation.id
        } catch {
            presentMessage("Could not create a chat.")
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
        clearPresentedError()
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
        clearPresentedError()
        // Keep `loginTask` and `isWaitingForSignIn` until this generation's
        // `performAuthentication` finishes so a retry cannot overlap it.
    }

    func submitAPIKey(_ key: String) async throws {
        clearPresentedError()
        chatSession.dismissBanner()
        try await auth.signInWithAPIKey(key)
        refreshCatalog()
    }

    func signOut() async {
        cancelAuthenticate()
        chatSession.stop()
        loginGeneration += 1
        loginTask = nil
        isWaitingForSignIn = false
        showingDeviceCodeSheet = false
        deviceUserCode = nil
        deviceVerificationURL = nil
        await auth.signOut()
    }

    func dismissPresentedError() {
        clearPresentedError()
        chatSession.dismissBanner()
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
            clearPresentedError()
            refreshCatalog()
        } catch is CancellationError {
            if isCurrentLogin(generation) {
                clearPresentedError()
            }
        } catch AuthError.cancelled {
            if isCurrentLogin(generation) {
                clearPresentedError()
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
            if isLoopbackBindFailure(error) || isLoopbackWaitTimeout(error) {
                loopbackServer?.cancel()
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
        let timeout = loopbackCodeTimeout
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
                    try await server.waitForCode(expectedState: stateBox.value, timeout: timeout)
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
                clearPresentedError()
            case .timedOut:
                presentMessage("Sign-in timed out.")
            case .invalidAPIKey:
                presentMessage("That API key was rejected.")
            case .stateMismatch, .missingCode:
                presentMessage("Sign-in could not be verified. Try again.")
            case .tokenExchange:
                presentMessage("Could not complete sign-in.")
            case .transport:
                presentMessage("Network error during sign-in.")
            case .signedOut:
                presentMessage("Signed out.")
            case .notEntitled:
                presentMessage(AuthError.notEntitledMessage, apiKeyCTA: true)
            }
        } else {
            presentMessage("Sign-in failed.")
        }
    }

    private func presentMessage(_ message: String, apiKeyCTA: Bool = false) {
        errorMessage = message
        showsAPIKeyCTA = apiKeyCTA
    }

    private func clearPresentedError() {
        errorMessage = nil
        showsAPIKeyCTA = false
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

private func isLoopbackWaitTimeout(_ error: Error) -> Bool {
    if case AuthError.timedOut = error { return true }
    return false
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

    fileprivate static func makeOnDiskContainer() throws -> ModelContainer {
        let directory = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Grok", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let url = directory.appendingPathComponent("Grok.store")
        let schema = Schema([Conversation.self, Message.self, Attachment.self])
        let configuration = ModelConfiguration(schema: schema, url: url, cloudKitDatabase: .none)
        return try ModelContainer(for: schema, configurations: configuration)
    }

    fileprivate static func loadLiveContainer() -> (ModelContainer, String?) {
        do {
            return (try makeOnDiskContainer(), nil)
        } catch {
            return (
                makeInMemoryContainer(),
                "Could not open Application Support/Grok. Chats in this session may not persist."
            )
        }
    }
}
