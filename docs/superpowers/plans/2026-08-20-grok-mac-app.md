# Grok for macOS v1 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Ship a native SwiftUI Mac app named Grok that signs in via browser OAuth (or API key) and streams chats against the xAI Responses API with model, effort, live search, attachments, and Imagine.

**Architecture:** Local-only SwiftUI app. Views bind to `AuthService` and `ChatSession`. `XAIClient` never reads Keychain. Tokens in a `SecretStore`. Conversations in SwiftData. SSE parsed by `StreamingEngine`. v2 MCP plugs into `ToolSurface` (empty in v1).

**Tech Stack:** Swift 6, SwiftUI, SwiftData, Swift Testing, macOS 15+, arm64, XcodeGen + `xcodebuild`, MIT.

**Spec:** `docs/superpowers/specs/2026-08-20-grok-mac-app-design.md`

## Global Constraints

- App name `Grok`; bundle ID `com.gireeshb.Grok`; MIT license
- Unofficial — About + README must say not affiliated with xAI
- macOS 15.0+, arm64-first; no App Sandbox (Developer ID distribution)
- No CloudKit, no telemetry, no live xAI calls in CI
- OAuth public client `b1a00492-073a-47ea-816f-4c329264a828`; scopes `openid offline_access api:access grok-cli:access`; `plan=generic`
- Transport: `https://api.x.ai/v1/responses` (stream) and `/images/generations`; never `store_messages`
- Work on branch `gireesh/grok-mac-v1` cut from `staging`; do not commit to `main`
- Test command (after Task 1): `xcodebuild -scheme Grok -destination 'platform=macOS,arch=arm64' -only-testing:GrokTests test`
- Every commit: complete sentences; no force-push

---

## File structure

```
.gitignore
LICENSE
README.md
project.yml                          # XcodeGen; source of truth for the xcodeproj
Grok.xcodeproj/                      # generated, checked in after xcodegen
Grok/
  GrokApp.swift
  Grok.entitlements
  AppIdentity.swift
  App/
    AppModel.swift                   # auth vs main, selected conversation
    AuthGateView.swift
    MainSplitView.swift
  Auth/
    AuthError.swift
    AuthKind.swift
    TokenSet.swift
    PKCE.swift
    OAuthConfig.swift
    CallbackParser.swift
    LoopbackServer.swift
    SecretStore.swift                # protocol + MemorySecretStore
    KeychainSecretStore.swift
    HTTPPerforming.swift
    URLSessionHTTP.swift
    OAuthClient.swift
    AuthService.swift
  API/
    XAIError.swift
    ModelCatalog.swift
    EffortRules.swift
    ResponsesBody.swift
    ImageBody.swift
    XAIClient.swift
    StreamingEngine.swift
  Chat/
    ToolSurface.swift
    ContextTrim.swift
    ChatSession.swift
  Store/
    ConversationTitle.swift
    DomainModels.swift               # SwiftData Conversation/Message/Attachment
    ConversationStore.swift
    AttachmentStore.swift
  UI/
    SidebarView.swift
    ChatThreadView.swift
    MessageBubbleView.swift
    MarkdownText.swift
    ComposerView.swift
    SettingsView.swift
  Resources/Assets.xcassets
GrokTests/
  PKCETests.swift
  CallbackParserTests.swift
  OAuthClientTests.swift
  AuthServiceTests.swift
  EffortRulesTests.swift
  ModelCatalogTests.swift
  ResponsesBodyTests.swift
  ImageBodyTests.swift
  StreamingEngineTests.swift
  ContextTrimTests.swift
  ConversationTitleTests.swift
  ConversationStoreTests.swift
  AttachmentStoreTests.swift
  ChatSessionTests.swift
  Fixtures/
    sse_text.txt
    sse_reasoning_search.txt
    sse_unknown_event.txt
    sse_error.txt
scripts/release.sh
```

Logic lives in small files. SwiftUI views do not call `URLSession`.

---

### Task 1: Scaffold the Mac app

**Files:**
- Create: `.gitignore`, `LICENSE`, `README.md`, `project.yml`, `Grok/GrokApp.swift`, `Grok/AppIdentity.swift`, `Grok/Grok.entitlements`, `Grok/Resources/Assets.xcassets/Contents.json`, `GrokTests/AppIdentityTests.swift`
- Generate: `Grok.xcodeproj/`

**Interfaces:**
- Consumes: nothing
- Produces: `enum AppIdentity { static let bundleID = "com.gireeshb.Grok"; static let displayName = "Grok"; static let unaffiliatedDisclaimer = "Unofficial. Not affiliated with xAI." }`
- Produces: scheme `Grok`, test bundle `GrokTests`, `@main struct GrokApp: App`

- [ ] **Step 1: Cut the branch**

```bash
git checkout staging
git checkout -b gireesh/grok-mac-v1
```

- [ ] **Step 2: Write the failing test**

Create `GrokTests/AppIdentityTests.swift`:

```swift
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
```

- [ ] **Step 3: Add project files**

`.gitignore`:

```
.DS_Store
DerivedData/
.build/
xcuserdata/
*.xcuserstate
.worktrees/
worktrees/
```

`LICENSE`: full MIT text, copyright `2026 Gireesh Bandlamudi`.

`README.md` must include the app name Grok, that it is unofficial and not affiliated with xAI, macOS 15+, MIT, and that OAuth may show “Grok Build” on the consent screen.

`project.yml`:

```yaml
name: Grok
options:
  bundleIdPrefix: com.gireeshb
  deploymentTarget:
    macOS: "15.0"
  createIntermediateGroups: true
  xcodeVersion: "26.0"
settings:
  base:
    SWIFT_VERSION: "6.0"
    MACOSX_DEPLOYMENT_TARGET: "15.0"
    MARKETING_VERSION: "0.1.0"
    CURRENT_PROJECT_VERSION: "1"
targets:
  Grok:
    type: application
    platform: macOS
    sources:
      - path: Grok
        excludes:
          - "**/.DS_Store"
    settings:
      base:
        PRODUCT_NAME: Grok
        PRODUCT_BUNDLE_IDENTIFIER: com.gireeshb.Grok
        GENERATE_INFOPLIST_FILE: YES
        INFOPLIST_KEY_CFBundleDisplayName: Grok
        INFOPLIST_KEY_LSApplicationCategoryType: public.app-category.productivity
        INFOPLIST_KEY_NSHumanReadableCopyright: "Unofficial. Not affiliated with xAI."
        INFOPLIST_KEY_LSMinimumSystemVersion: "15.0"
        CODE_SIGN_ENTITLEMENTS: Grok/Grok.entitlements
        CODE_SIGN_IDENTITY: "-"
        ENABLE_APP_SANDBOX: NO
        ENABLE_HARDENED_RUNTIME: YES
        COMBINE_HIDPI_IMAGES: YES
        SWIFT_STRICT_CONCURRENCY: complete
    entitlements:
      path: Grok/Grok.entitlements
  GrokTests:
    type: bundle.unit-test
    platform: macOS
    sources: [GrokTests]
    dependencies:
      - target: Grok
    settings:
      base:
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: com.gireeshb.GrokTests
        CODE_SIGN_IDENTITY: "-"
```

`Grok/Grok.entitlements`:

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>com.apple.security.network.client</key>
  <true/>
  <key>com.apple.security.files.user-selected.read-only</key>
  <true/>
</dict>
</plist>
```

`Grok/AppIdentity.swift` — the enum above.

`Grok/GrokApp.swift`:

```swift
import SwiftUI

@main
struct GrokApp: App {
    var body: some Scene {
        WindowGroup {
            Text(AppIdentity.displayName)
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Grok") {}
            }
        }
    }
}
```

Minimal `Assets.xcassets/Contents.json`:

```json
{ "info": { "author": "xcode", "version": 1 } }
```

- [ ] **Step 4: Generate the project and run tests**

```bash
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -scheme Grok -destination 'platform=macOS,arch=arm64' -only-testing:GrokTests test
```

Expected: PASS (2 tests). If `xcodegen` schema differs, fix `project.yml` until `xcodebuild -list` shows scheme `Grok` and tests pass.

- [ ] **Step 5: Commit**

```bash
git add .gitignore LICENSE README.md project.yml Grok.xcodeproj Grok GrokTests
git commit -m "$(cat <<'EOF'
Add Grok macOS app scaffold with XcodeGen and identity tests.

Empty window, MIT license, and an unaffiliated disclaimer. Tests lock the bundle ID.
EOF
)"
```

---

### Task 2: PKCE, OAuth URLs, callback parsing

**Files:**
- Create: `Grok/Auth/PKCE.swift`, `Grok/Auth/OAuthConfig.swift`, `Grok/Auth/CallbackParser.swift`, `Grok/Auth/AuthError.swift`, `GrokTests/PKCETests.swift`, `GrokTests/CallbackParserTests.swift`

**Interfaces:**
- Consumes: nothing
- Produces:

```swift
enum AuthError: Error, Equatable, Sendable {
    case cancelled
    case timedOut
    case stateMismatch
    case missingCode
    case signedOut
    case notEntitled
    case invalidAPIKey
    case tokenExchange(String)
    case transport(String)
}

struct PKCE: Equatable, Sendable {
    var verifier: String
    var challenge: String
    static func generate(entropy: [UInt8]) -> PKCE
}

enum OAuthConfig {
    static let clientID = "b1a00492-073a-47ea-816f-4c329264a828"
    static let authorizationEndpoint = URL(string: "https://auth.x.ai/oauth2/authorize")!
    static let tokenEndpoint = URL(string: "https://auth.x.ai/oauth2/token")!
    static let deviceEndpoint = URL(string: "https://auth.x.ai/oauth2/device/code")!
    static let revokeEndpoint = URL(string: "https://auth.x.ai/oauth2/revoke")!
    static let userInfoEndpoint = URL(string: "https://auth.x.ai/oauth2/userinfo")!
    static let scopes = "openid offline_access api:access grok-cli:access"
    static let scopesWithoutAPIAccess = "openid offline_access grok-cli:access"
    static func authorizeURL(redirectURI: URL, challenge: String, state: String, nonce: String, scopes: String = scopes) -> URL
}

enum CallbackParser {
    static func parse(url: URL, expectedState: String) throws -> String
}
```

- [ ] **Step 1: Write failing PKCE tests**

```swift
import Testing
import Foundation
@testable import Grok

struct PKCETests {
    @Test func challengeIsS256OfVerifier() throws {
        let entropy = [UInt8](repeating: 1, count: 48)
        let pkce = PKCE.generate(entropy: entropy)
        #expect(!pkce.verifier.isEmpty)
        #expect(pkce.challenge != pkce.verifier)
        #expect(!pkce.verifier.contains("+"))
        #expect(!pkce.verifier.contains("/"))
        #expect(!pkce.challenge.contains("="))
    }

    @Test func sameEntropySameOutput() {
        let entropy = [UInt8](0..<48)
        #expect(PKCE.generate(entropy: entropy) == PKCE.generate(entropy: entropy))
    }
}

struct CallbackParserTests {
    @Test func extractsCodeWhenStateMatches() throws {
        let url = URL(string: "http://127.0.0.1:1234/callback?code=abc&state=xyz")!
        #expect(try CallbackParser.parse(url: url, expectedState: "xyz") == "abc")
    }

    @Test func rejectsStateMismatch() {
        let url = URL(string: "http://127.0.0.1:1234/callback?code=abc&state=nope")!
        #expect(throws: AuthError.stateMismatch) {
            try CallbackParser.parse(url: url, expectedState: "xyz")
        }
    }

    @Test func rejectsMissingCode() {
        let url = URL(string: "http://127.0.0.1:1234/callback?state=xyz")!
        #expect(throws: AuthError.missingCode) {
            try CallbackParser.parse(url: url, expectedState: "xyz")
        }
    }
}

struct OAuthConfigTests {
    @Test func authorizeURLContainsRequiredQueryItems() throws {
        let redirect = URL(string: "http://127.0.0.1:9999/callback")!
        let url = OAuthConfig.authorizeURL(
            redirectURI: redirect,
            challenge: "chal",
            state: "st",
            nonce: "nn"
        )
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)!.queryItems!
        func q(_ name: String) -> String? { items.first { $0.name == name }?.value }
        #expect(q("response_type") == "code")
        #expect(q("client_id") == OAuthConfig.clientID)
        #expect(q("redirect_uri") == redirect.absoluteString)
        #expect(q("scope") == OAuthConfig.scopes)
        #expect(q("code_challenge") == "chal")
        #expect(q("code_challenge_method") == "S256")
        #expect(q("state") == "st")
        #expect(q("nonce") == "nn")
        #expect(q("plan") == "generic")
    }
}
```

- [ ] **Step 2: Run tests to verify they fail**

```bash
xcodegen generate
xcodebuild -scheme Grok -destination 'platform=macOS,arch=arm64' -only-testing:GrokTests test
```

Expected: FAIL — `PKCE` / `CallbackParser` / `OAuthConfig` not found.

- [ ] **Step 3: Implement**

`PKCE.generate`: 48-byte entropy → base64url verifier; `challenge` = base64url(`SHA256(verifier UTF-8)`), no padding.

`CallbackParser.parse`: read `code` and `state` query items; throw `stateMismatch` or `missingCode`.

`OAuthConfig.authorizeURL`: `https://auth.x.ai/oauth2/authorize` with the query items in the test.

Do not log the code or verifier.

- [ ] **Step 4: Run tests to verify they pass**

Same `xcodebuild` command. Expected: PASS.

- [ ] **Step 5: Commit**

```bash
git add Grok/Auth GrokTests
git commit -m "$(cat <<'EOF'
Add PKCE, OAuth authorize URL builder, and callback parser.

Loopback OAuth needs S256 challenges, plan=generic, and strict state matching before any token exchange.
EOF
)"
```

---

### Task 3: Secret store, OAuth client, AuthService

**Files:**
- Create: `Grok/Auth/AuthKind.swift`, `Grok/Auth/TokenSet.swift`, `Grok/Auth/SecretStore.swift`, `Grok/Auth/KeychainSecretStore.swift`, `Grok/Auth/HTTPPerforming.swift`, `Grok/Auth/URLSessionHTTP.swift`, `Grok/Auth/LoopbackServer.swift`, `Grok/Auth/OAuthClient.swift`, `Grok/Auth/AuthService.swift`, `GrokTests/OAuthClientTests.swift`, `GrokTests/AuthServiceTests.swift`, `GrokTests/LoopbackServerTests.swift`

**Interfaces:**
- Consumes: `PKCE`, `OAuthConfig`, `CallbackParser`, `AuthError`
- Produces:

```swift
enum AuthKind: String, Codable, Sendable { case oauth, apiKey }

struct TokenSet: Codable, Equatable, Sendable {
    var accessToken: String
    var refreshToken: String?
    var expiresAt: Date
    var tokenType: String
    var scopes: String?
}

protocol SecretStore: Sendable {
    func get(_ key: String) throws -> Data?
    func set(_ key: String, value: Data) throws
    func delete(_ key: String) throws
}

struct MemorySecretStore: SecretStore { /* actor-isolated or lock; in-memory dictionary */ }

protocol HTTPPerforming: Sendable {
    func perform(_ request: HTTPRequest) async throws -> HTTPResponse
    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<Data, Error>
}

struct HTTPRequest: Sendable {
    var method: String
    var url: URL
    var headers: [String: String]
    var body: Data?
}

struct HTTPResponse: Sendable {
    var status: Int
    var headers: [String: String]
    var body: Data
}

protocol Clock: Sendable { func now() -> Date }
struct SystemClock: Clock { func now() -> Date { Date() } }
struct FixedClock: Clock { var date: Date; func now() -> Date { date } }

struct UserInfo: Equatable, Sendable { var email: String?; var name: String? }

struct OAuthClient: Sendable {
    var http: any HTTPPerforming
    func exchangeCode(_ code: String, redirectURI: URL, verifier: String) async throws -> TokenSet
    func refresh(_ refreshToken: String) async throws -> TokenSet
    func revoke(token: String) async
    func userInfo(accessToken: String) async throws -> UserInfo
    func requestDeviceCode(scopes: String) async throws -> DeviceCode
    func pollDevice(deviceCode: String) async throws -> TokenSet?
}

struct DeviceCode: Sendable {
    var deviceCode: String
    var userCode: String
    var verificationURL: URL
    var interval: TimeInterval
    var expiresIn: TimeInterval
}

@MainActor
final class AuthService: ObservableObject {
    @Published private(set) var isAuthenticated: Bool
    @Published private(set) var activeKind: AuthKind?
    @Published private(set) var userEmail: String?
    @Published private(set) var userName: String?

    init(store: any SecretStore, oauth: OAuthClient, clock: any Clock, modelsValidator: @escaping (String) async throws -> Void)

    func accessToken() async throws -> String
    func signInWithAPIKey(_ key: String) async throws
    func completeOAuth(tokens: TokenSet) async throws
    func signOut() async
}
```

Keychain keys: `oauth.tokens`, `apiKey`, `activeKind` (string `oauth` / `apiKey`).

Refresh skew: if `expiresAt <= clock.now() + 60s`, refresh. On HTTP 400/401 with `invalid_grant` in body → delete OAuth secrets, set unauthenticated, throw `AuthError.signedOut`.

API key: `modelsValidator` is injected so this task does not need `XAIClient`. Real wiring in Task 6. For tests, a stub that throws `AuthError.invalidAPIKey` on `"bad"` and succeeds otherwise.

`OAuthClient.exchangeCode` POSTs `application/x-www-form-urlencoded`: `grant_type=authorization_code&code&redirect_uri&code_verifier&client_id`. Parse JSON `access_token`, `refresh_token`, `expires_in`, `token_type`, `scope`. `expiresAt = clock.now() + expires_in` (default 3600 if missing).

`LoopbackServer`: bind `127.0.0.1` port `0`, path `/callback`. `start()` → `URL` redirectURI. `waitForCode(expectedState:timeout:)` → `String` code or `AuthError.timedOut` / `cancelled`. After one request, stop listening. Respond with a tiny HTML “You can close this window”.

Add `GrokTests/LoopbackServerTests.swift`: start the server, `URLSession.shared.data(from: redirectURI.appending(queryItems: [URLQueryItem(name: "code", value: "abc"), URLQueryItem(name: "state", value: "st")]))`, assert `waitForCode(expectedState: "st")` returns `"abc"`. A second test: wait with `timeout: 0.2` and no request throws `AuthError.timedOut`.

Do not print tokens. Redact `code=` if any debug string is built.

- [ ] **Step 1: Write failing AuthService tests**

```swift
import Testing
import Foundation
@testable import Grok

struct AuthServiceTests {
    @MainActor
    @Test func apiKeyBecomesActiveToken() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        let clock = FixedClock(date: Date(timeIntervalSince1970: 1_000_000))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http),
            clock: clock,
            modelsValidator: { key in if key == "bad" { throw AuthError.invalidAPIKey } }
        )
        try await service.signInWithAPIKey("xai-good")
        #expect(service.isAuthenticated)
        #expect(service.activeKind == .apiKey)
        #expect(try await service.accessToken() == "xai-good")
    }

    @MainActor
    @Test func badAPIKeyIsNotStored() async {
        let store = MemorySecretStore()
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: MockHTTP()),
            clock: FixedClock(date: Date()),
            modelsValidator: { key in if key == "bad" { throw AuthError.invalidAPIKey } }
        )
        await #expect(throws: AuthError.invalidAPIKey) {
            try await service.signInWithAPIKey("bad")
        }
        #expect(service.isAuthenticated == false)
        #expect(try store.get("apiKey") == nil)
    }

    @MainActor
    @Test func oauthAccessTokenRefreshesBeforeExpiry() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { req in
            if req.url == OAuthConfig.tokenEndpoint {
                return HTTPResponse(
                    status: 200,
                    headers: [:],
                    body: Data(#"{"access_token":"new","refresh_token":"r2","expires_in":3600,"token_type":"Bearer"}"#.utf8)
                )
            }
            return HTTPResponse(status: 500, headers: [:], body: Data())
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let tokens = TokenSet(
            accessToken: "old",
            refreshToken: "r1",
            expiresAt: now.addingTimeInterval(30),
            tokenType: "Bearer",
            scopes: nil
        )
        try store.set("oauth.tokens", value: JSONEncoder().encode(tokens))
        try store.set("activeKind", value: Data("oauth".utf8))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http, clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        let token = try await service.accessToken()
        #expect(token == "new")
    }

    @MainActor
    @Test func invalidGrantSignsOut() async {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { _ in
            HTTPResponse(
                status: 400,
                headers: [:],
                body: Data(#"{"error":"invalid_grant"}"#.utf8)
            )
        }
        let now = Date(timeIntervalSince1970: 1_000_000)
        let tokens = TokenSet(
            accessToken: "old",
            refreshToken: "r1",
            expiresAt: now.addingTimeInterval(10),
            tokenType: "Bearer",
            scopes: nil
        )
        try? store.set("oauth.tokens", value: JSONEncoder().encode(tokens))
        try? store.set("activeKind", value: Data("oauth".utf8))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http, clock: FixedClock(date: now)),
            clock: FixedClock(date: now),
            modelsValidator: { _ in }
        )
        await #expect(throws: AuthError.signedOut) {
            _ = try await service.accessToken()
        }
        #expect(service.isAuthenticated == false)
    }

    @MainActor
    @Test func signOutClearsSecretsButDoesNotThrowIfRevokeFails() async throws {
        let store = MemorySecretStore()
        let http = MockHTTP()
        http.onRequest = { _ in HTTPResponse(status: 500, headers: [:], body: Data()) }
        try store.set("apiKey", value: Data("xai-z".utf8))
        try store.set("activeKind", value: Data("apiKey".utf8))
        let service = AuthService(
            store: store,
            oauth: OAuthClient(http: http),
            clock: FixedClock(date: Date()),
            modelsValidator: { _ in }
        )
        try await service.signInWithAPIKey("xai-z")
        await service.signOut()
        #expect(service.isAuthenticated == false)
        #expect(try store.get("apiKey") == nil)
    }
}
```

`MockHTTP` is a test helper class: `var onRequest: (HTTPRequest) -> HTTPResponse`. Put it in `GrokTests/OAuthClientTests.swift` as well.

OAuthClient tests: `exchangeCode` encodes form fields; `refresh` uses `grant_type=refresh_token`; 400 `invalid_grant` maps to `AuthError.signedOut`.

- [ ] **Step 2: Run tests to verify they fail**

Expected: FAIL — types missing.

- [ ] **Step 3: Implement** `MemorySecretStore`, `KeychainSecretStore` (service `com.gireeshb.Grok`, accessible this-device), `OAuthClient`, `AuthService`. `KeychainSecretStore` is unused by tests; still implement now so Task 4 can construct the real app.

`OAuthClient` needs `clock: any Clock = SystemClock()` for `expiresAt`.

If token endpoint returns 400 because of scopes, `AuthService` OAuth completion (Task 4) retries authorize with `scopesWithoutAPIAccess`. Not required in this task’s tests; add a comment on `OAuthConfig.scopesWithoutAPIAccess` and a helper `func tokenRequestScopes` used in Task 4.

- [ ] **Step 4: Run tests to verify they pass**

- [ ] **Step 5: Commit**

```bash
git add Grok/Auth GrokTests
git commit -m "$(cat <<'EOF'
Add AuthService with API key, OAuth token refresh, and Keychain store.

Invalid grant signs the user out. Revoke failures do not block sign-out. Secrets stay out of UserDefaults.
EOF
)"
```

---

### Task 4: Auth gate UI

**Files:**
- Create: `Grok/App/AppModel.swift`, `Grok/App/AuthGateView.swift`, `Grok/App/MainSplitView.swift` (placeholder)
- Modify: `Grok/GrokApp.swift`

**Interfaces:**
- Consumes: `AuthService`, `OAuthClient`, `LoopbackServer`, `OAuthConfig`, `PKCE`, `AppIdentity`
- Produces: `AuthGateView` with **Authenticate**, **Use API key**, footer disclaimer; `AppModel` switches root on `isAuthenticated`

- [ ] **Step 1: Write failing tests for the login coordinator (not SwiftUI)**

Add `Grok/Auth/BrowserOAuthLogin.swift` and tests:

```swift
struct BrowserOAuthLogin {
    var makePKCE: () -> PKCE
    var makeState: () -> String
    var makeNonce: () -> String
    var startLoopback: () throws -> (redirectURI: URL, wait: () async throws -> String)
    var openURL: (URL) -> Void
    var oauth: OAuthClient

    func run() async throws -> TokenSet
}
```

Test: given wait returns `"the-code"`, `openURL` is called with a URL whose `state` matches, `exchangeCode` is invoked with that code, tokens returned. Test: wait throws `AuthError.timedOut` → no exchange. Test: `startLoopback` throws → caller (AppModel) will use device-code; for this type, just surface the error.

- [ ] **Step 2: Run tests — FAIL**

- [ ] **Step 3: Implement `BrowserOAuthLogin.run()`**

1. PKCE, state, nonce
2. Start loopback `/callback`
3. `openURL(OAuthConfig.authorizeURL(...))`
4. `code = try await wait()`
5. `return try await oauth.exchangeCode(...)`

Implement `LoopbackServer` for real if not done: `NWListener` on `127.0.0.1`, ephemeral port, parse first GET, write HTTP 200 HTML, close.

Wire `GrokApp`:

```swift
@main
struct GrokApp: App {
    @StateObject private var model = AppModel.live()
    var body: some Scene {
        WindowGroup {
            if model.auth.isAuthenticated {
                MainSplitView()
                    .environmentObject(model)
            } else {
                AuthGateView()
                    .environmentObject(model)
            }
        }
        .defaultSize(width: 1100, height: 740)
        .windowResizability(.contentMinSize)
        Settings { SettingsPlaceholder() }
    }
}
```

`AuthGateView`: title Grok, button Authenticate (shows ProgressView “Waiting for sign-in…” + Cancel), button Use API key → sheet with SecureField, footer `AppIdentity.unaffiliatedDisclaimer` plus “The browser may say Grok Build.” Cancel calls `AuthError.cancelled` path.

`AppModel.authenticateTapped()`: try `BrowserOAuthLogin`; on loopback bind failure, start device-code sheet (user code + URL, open verification URL, poll). On success `completeOAuth`. On inference we cannot yet detect 403; leave `notEntitled` mapping for ChatSession.

Placeholder `MainSplitView`: `Text("Signed in")`. Placeholder Settings: Sign out button calling `auth.signOut()`.

- [ ] **Step 4: Run unit tests PASS.** Manually: `xcodebuild -scheme Grok -destination 'platform=macOS,arch=arm64' build` must succeed.

- [ ] **Step 5: Commit**

```bash
git add Grok GrokTests
git commit -m "$(cat <<'EOF'
Add Authenticate gate with loopback OAuth and API key sheet.

Cancel stops the local callback server. Device-code is the bind-failure fallback.
EOF
)"
```

---

### Task 5: SwiftData conversations and titles

**Files:**
- Create: `Grok/Store/DomainModels.swift`, `Grok/Store/ConversationStore.swift`, `Grok/Store/ConversationTitle.swift`, `Grok/Store/AttachmentStore.swift`, `GrokTests/ConversationTitleTests.swift`, `GrokTests/ConversationStoreTests.swift`, `GrokTests/AttachmentStoreTests.swift`

**Interfaces:**
- Consumes: nothing from auth
- Produces:

```swift
enum Role: String, Codable { case user, assistant, system }
enum MessageStatus: String, Codable { case streaming, complete, error, cancelled }
enum AttachmentKind: String, Codable { case image, pdf, text, other }
enum Effort: String, Codable, CaseIterable, Sendable {
    case none, low, medium, high, xhigh
}

@Model final class Conversation {
    var id: UUID
    var title: String
    var createdAt: Date
    var updatedAt: Date
    var modelID: String
    var effortRaw: String?          // Effort.rawValue or nil
    var searchEnabled: Bool
    @Relationship(deleteRule: .cascade) var messages: [Message]
}

@Model final class Message {
    var id: UUID
    var roleRaw: String
    var createdAt: Date
    var statusRaw: String
    var text: String
    var reasoning: String?
    var citationsJSON: Data?
    var errorMessage: String?
    var encryptedReasoning: Data?
    var conversation: Conversation?
    @Relationship(deleteRule: .cascade) var attachments: [Attachment]
    @Relationship(deleteRule: .cascade) var generatedImages: [Attachment]
}

@Model final class Attachment {
    var id: UUID
    var filename: String
    var uti: String
    var byteSize: Int
    var relativePath: String
    var kindRaw: String
}

enum ConversationTitle {
    static func make(from firstUserLine: String, maxGraphemes: Int = 60) -> String
}

@MainActor
final class ConversationStore {
    init(container: ModelContainer)
    func create(modelID: String, effort: Effort?, searchEnabled: Bool) throws -> Conversation
    func allNewestFirst() throws -> [Conversation]
    func rename(_ conversation: Conversation, title: String) throws
    func delete(_ conversation: Conversation, files: AttachmentStore) throws
    func appendMessage(...) throws -> Message
}

struct AttachmentStore {
    var root: URL   // Application Support/Grok/attachments
    func directory(for conversationID: UUID) -> URL
    func copyIn(conversationID: UUID, id: UUID, from source: URL) throws -> (relativePath: String, byteSize: Int)
    func write(conversationID: UUID, id: UUID, filename: String, data: Data) throws -> String
    func deleteAll(conversationID: UUID) throws
}
```

- [ ] **Step 1: Write failing tests**

Title: `"  hello   world  "` → `"hello world"`; 80-grapheme string truncated to 60; empty → `"New chat"`.

Store: in-memory `ModelContainer` (`isStoredInMemoryOnly: true`). Create conversation, append user+assistant, rename, delete. After delete, `AttachmentStore` temp root has no `conversationID` directory.

AttachmentStore: write data, file exists at `root/conversationID/attachmentID`; `deleteAll` removes the directory.

- [ ] **Step 2: Run — FAIL**

- [ ] **Step 3: Implement** the models and stores. Application Support path: `FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0].appendingPathComponent("Grok/attachments", isDirectory: true)`.

- [ ] **Step 4: Run — PASS**

- [ ] **Step 5: Commit**

```bash
git add Grok/Store GrokTests
git commit -m "$(cat <<'EOF'
Add SwiftData conversations and local attachment file store.

Deleting a conversation cascades messages and removes copied files. Titles come from the first user line.
EOF
)"
```

---

### Task 6: xAI client encoding and StreamingEngine

**Files:**
- Create: `Grok/API/XAIError.swift`, `Grok/API/ModelCatalog.swift`, `Grok/API/EffortRules.swift`, `Grok/API/ResponsesBody.swift`, `Grok/API/ImageBody.swift`, `Grok/API/XAIClient.swift`, `Grok/API/StreamingEngine.swift`, matching tests, `GrokTests/Fixtures/*.txt`

**Interfaces:**
- Consumes: `HTTPPerforming`, `Effort`, `Role`, `MessageStatus`
- Produces:

```swift
enum XAIError: Error, Equatable {
    case unauthorized
    case notEntitled          // HTTP 403
    case rateLimited(retryAfter: TimeInterval?)
    case server(status: Int, message: String)
    case transport(String)
    case emptyCatalog
}

struct ModelInfo: Equatable, Sendable {
    var id: String
    var kind: Kind
    enum Kind: Sendable { case chat, image, other }
}

enum ModelCatalog {
    static let fallbackChat = ["grok-4.6", "grok-4.5", "grok-4.3", "grok-build-0.1"]
    static let fallbackImagine = "grok-imagine-image"
    static func parse(json: Data) -> [ModelInfo]
    static func defaultChat(in models: [ModelInfo]) -> String
    static func partition(_ models: [ModelInfo]) -> (chat: [ModelInfo], image: [ModelInfo])
}

enum EffortRules {
    static func allowed(for modelID: String) -> [Effort]
    static func `default`(for modelID: String) -> Effort?
    static func encode(effort: Effort?, modelID: String) -> String? // nil → omit field
}

struct ChatTurnInput: Sendable {
    var role: Role
    var text: String
    var status: MessageStatus
    var imageDataURLs: [String]
    var extraTextParts: [String]
    var encryptedReasoning: Data?
}

enum ResponsesBody {
    static func encode(
        model: String,
        effort: Effort?,
        searchEnabled: Bool,
        turns: [ChatTurnInput]
    ) throws -> Data
}

enum ImageBody {
    static func encode(model: String, prompt: String, n: Int, aspectRatio: String) throws -> Data
}

struct XAIClient: Sendable {
    var http: any HTTPPerforming
    var baseURL: URL  // https://api.x.ai/v1
    func models(bearer: String) async throws -> [ModelInfo]
    func streamResponses(bearer: String, body: Data) -> AsyncThrowingStream<Data, Error>
    func generateImages(bearer: String, body: Data) async throws -> Data
}

enum StreamEvent: Equatable, Sendable {
    case reasoningDelta(String)
    case textDelta(String)
    case searchStarted(kind: String) // "web" or "x"
    case citations([String])
    case encryptedReasoning(Data)
    case completed
    case error(String)
}

enum StreamingEngine {
    static func events(from sseBytes: Data) -> [StreamEvent]
    static func consume<S: AsyncSequence>(
        _ chunks: S
    ) -> AsyncThrowingStream<StreamEvent, Error> where S.Element == Data
}
```

**Effort rules (lock in tests):**

- `grok-4.6` → `[low, medium, high, xhigh]`, default `high`
- `grok-4.5` → `[low, medium, high]`, default `high`
- `grok-4.3` → `[none, low, medium, high]`, default `low`
- other → `[]`, default `nil`, encode returns `nil`

**Responses JSON (tests lock this shape):**

```json
{
  "model": "grok-4.6",
  "stream": true,
  "input": [
    { "role": "user", "content": [ { "type": "input_text", "text": "Hi" } ] }
  ],
  "reasoning": { "effort": "high" },
  "include": ["reasoning.encrypted_content"]
}
```

When `searchEnabled`: add `"tools": [{"type":"web_search"},{"type":"x_search"}]` and append `"web_search_call.action.sources"` to `include`. Skip assistant turns with `status == .error` and empty text. Never set `store_messages`.

**Imagine JSON:**

```json
{
  "model": "grok-imagine-image",
  "prompt": "a cat",
  "n": 1,
  "aspect_ratio": "16:9",
  "response_format": "b64_json"
}
```

**SSE fixtures:** lines of `event:` / `data:`. Parser: split on `\n\n`, JSON-decode `data`, switch on `type`:

| `type` | event |
|---|---|
| `response.output_text.delta` | `textDelta` from `delta` string |
| `response.reasoning_text.delta` or `response.reasoning.delta` | `reasoningDelta` |
| `response.web_search_call.in_progress` / `added` | `searchStarted("web")` |
| `response.x_search_call.in_progress` / `added` | `searchStarted("x")` |
| `response.output_text.annotation.added` with url, or `web_search_call.action.sources` | `citations` |
| `response.completed` | `completed` |
| `error` | `error` |
| anything else | ignore |

Unknown events must not fail. `consume` buffers incomplete SSE frames across chunks. Cancel of the async stream stops delivery (test with a throwing/cancelled sequence).

`XAIClient.models`: GET `/models`, map 401 → `.unauthorized`, 403 → `.notEntitled`. Empty list after parse → caller uses fallback (client returns `[]`; catalog default handles it).

- [ ] **Step 1: Write failing tests** for EffortRules, ModelCatalog.parse (`id` + `owned_by`; treat id containing `imagine-image` as `.image`, `imagine-video` as `.other`, else `.chat`), ResponsesBody (search on/off, skip empty error assistant, omit effort for unknown model), ImageBody, StreamingEngine fixtures.

- [ ] **Step 2: Run — FAIL**

- [ ] **Step 3: Implement**

- [ ] **Step 4: Run — PASS**

- [ ] **Step 5: Commit**

```bash
git add Grok/API GrokTests
git commit -m "$(cat <<'EOF'
Add xAI Responses/Imagine encoders and an SSE streaming engine.

Tests lock effort rules, tool payloads, and unknown-event tolerance. No live network.
EOF
)"
```

---

### Task 7: ChatSession, context trim, ToolSurface

**Files:**
- Create: `Grok/Chat/ToolSurface.swift`, `Grok/Chat/ContextTrim.swift`, `Grok/Chat/ChatSession.swift`, `GrokTests/ContextTrimTests.swift`, `GrokTests/ChatSessionTests.swift`

**Interfaces:**
- Consumes: `AuthService`, `XAIClient`, `StreamingEngine`, `ConversationStore`, `AttachmentStore`, `ResponsesBody`, `XAIError`, `EffortRules`
- Produces:

```swift
protocol ToolSurface: Sendable {
    var tools: [ToolDefinition] { get }
    func call(_ name: String, arguments: Data) async throws -> Data
}
struct ToolDefinition: Sendable { var name: String; var description: String; var jsonSchema: Data }

enum ContextTrim {
    static func apply(_ turns: [ChatTurnInput], maxChars: Int) -> [ChatTurnInput]
}

@MainActor
final class ChatSession: ObservableObject {
    @Published private(set) var isStreaming: Bool
    @Published var activityChip: String?

    init(
        auth: AuthService,
        client: XAIClient,
        store: ConversationStore,
        attachments: AttachmentStore,
        tools: [any ToolSurface] = []
    )

    func send(conversation: Conversation, text: String, attachmentIDs: [UUID]) async
    func stop()
    func retry(conversation: Conversation) async
}
```

**Context trim tests:** maxChars small; three user/assistant pairs + latest user; output keeps latest user and drops oldest pairs. Never drops the last turn even if it alone exceeds maxChars.

**ChatSession tests** (in-memory store + MockHTTP that yields SSE bytes via `streamResponses` — extend `HTTPPerforming` with:

```swift
protocol HTTPPerforming: Sendable {
    func perform(_ request: HTTPRequest) async throws -> HTTPResponse
    func stream(_ request: HTTPRequest) -> AsyncThrowingStream<Data, Error>
}
```

`MockHTTP.stream` yields the body chunks registered in the test.

Tests:

1. Persist user message **before** any HTTP; assistant row `status=streaming` then `complete` with concatenated text.
2. Second `send` while streaming is a no-op (`isStreaming` stays true, message count unchanged).
3. `stop()` → assistant `cancelled`, partial text kept.
4. HTTP 403 → assistant `error`, `errorMessage` mentions API key; do not treat as signed out.
5. HTTP 401 → one `accessToken` refresh path: MockHTTP first stream 401, then 200 SSE; still completes. (If `AuthService` uses API key, 401 maps to error without refresh — test with oauth tokens that do not need refresh plus client retry once.)
6. `searchEnabled == false` → request body has no `tools` key.
7. `searchEnabled == true` → body contains `web_search` and `x_search`.
8. Retry after error appends a **new** assistant message; the error row remains.
9. v1 `tools: []` → no client function tools in body.

401 retry lives in `ChatSession.send`: catch `XAIError.unauthorized`, call `accessToken()` again, retry **once**.

- [ ] **Step 1: Write failing tests**

- [ ] **Step 2: Run — FAIL**

- [ ] **Step 3: Implement ChatSession**

Algorithm for `send`:

1. If `isStreaming` { return }
2. `isStreaming = true`
3. Append user message (title if first user line via `ConversationTitle.make`)
4. Append assistant streaming message
5. Build `ChatTurnInput`s from conversation messages; `ContextTrim.apply(..., maxChars: 400_000)`
6. `ResponsesBody.encode`
7. `bearer = try await auth.accessToken()`
8. For each `StreamEvent` update the assistant message + `activityChip`
9. On complete/error/cancel persist status; `isStreaming = false`

`stop` cancels an `Task` stored on the session.

- [ ] **Step 4: Run — PASS**

- [ ] **Step 5: Commit**

```bash
git add Grok/Chat GrokTests Grok/Auth/HTTPPerforming.swift
git commit -m "$(cat <<'EOF'
Add ChatSession turn loop with cancel, retry, and context trim.

User messages persist before the network call. 403 is entitlement, not a bad session. Client tools stay an empty ToolSurface list.
EOF
)"
```

---

### Task 8: Main chat UI (sidebar, transcript, composer, markdown)

**Files:**
- Create: `Grok/UI/SidebarView.swift`, `Grok/UI/ChatThreadView.swift`, `Grok/UI/MessageBubbleView.swift`, `Grok/UI/MarkdownText.swift`, `Grok/UI/ComposerView.swift`
- Modify: `Grok/App/MainSplitView.swift`, `Grok/App/AppModel.swift`, `Grok/GrokApp.swift`
- Test: `GrokTests/MarkdownTextTests.swift` (if you extract a pure `MarkdownText.attributed(from:)`), otherwise no new tests; Task 7 already covers the loop

**Interfaces:**
- Consumes: `AppModel`, `ConversationStore`, `ChatSession`, `AuthService`
- Produces: `NavigationSplitView` sidebar + thread matching spec §8

- [ ] **Step 1: Write failing test for markdown helper**

```swift
enum MarkdownText {
    static func attributed(_ source: String) -> AttributedString
}
```

Test: `"**bold**"` contains a bold run; `` "`code`" `` is monospaced; links parse. Use `AttributedString(markdown:options:)` with `inferred` syntax / `full` interpreted syntax as available on macOS 15.

- [ ] **Step 2: Run — FAIL**

- [ ] **Step 3: Implement UI**

`MainSplitView`: `NavigationSplitView` column width 260. Sidebar: “Grok” label, **New Chat** (`⌘N` via commands), `List` of conversations (title + `RelativeDateTimeFormatter`), account chip (`userEmail` / `userName`, Sign out).

`ChatThreadView`: toolbar title (`TextField`), model/effort/search come in Task 9 — leave a `HStack` placeholder `EmptyView()` named `ConversationToolbar` so Task 9 only fills that view.

Transcript: `ScrollView` + `LazyVStack`; user bubble vs assistant; thinking `DisclosureGroup` (expanded while streaming and reasoning non-empty; collapsed when complete); citations as `Link` pills; error + Retry; streaming cursor `Text(isStreaming ? "▍" : "")`.

Auto-scroll: keep `userPinnedToBottom = true` by default. Set it `false` when the user scrolls up more than 40pt from the bottom; set it `true` when they scroll back to the bottom. While `userPinnedToBottom` is true, `ScrollViewReader.scrollTo(bottomID)` on each assistant text change.

Composer: `TextEditor`; **Enter** sends, **Shift+Enter** newline — use `.onKeyPress` / `NSEvent` local monitor. `⌘Enter` sends. Send disabled when trimmed text empty. Stop button while `chatSession.isStreaming`. `Esc` stop via `keyboardShortcut(.cancelAction)`.

Empty conversation: centered “Ask Grok” + composer.

Wire `AppModel.live()` with real `KeychainSecretStore`, `URLSessionHTTP`, SwiftData container at Application Support/`Grok/Grok.store`.

- [ ] **Step 4: Tests PASS; `xcodebuild ... build` succeeds**

- [ ] **Step 5: Commit**

```bash
git add Grok GrokTests
git commit -m "$(cat <<'EOF'
Add the main split chat UI with markdown transcript and composer.

Enter sends, Shift+Enter inserts a newline, and Esc stops generation. No WebView.
EOF
)"
```

---

### Task 9: Model, effort, live search toolbar + catalog cache

**Files:**
- Create: `Grok/API/ModelCatalogCache.swift`, `Grok/UI/ConversationToolbar.swift`
- Modify: `ChatThreadView`, `AppModel`, `ConversationStore.create` defaults
- Test: `GrokTests/ModelCatalogCacheTests.swift`, `GrokTests/EffortRulesTests.swift` (already exist; add toolbar mapping tests in `EffortRulesTests` if missing)

**Interfaces:**

```swift
actor ModelCatalogCache {
    func refresh(using client: XAIClient, bearer: String, now: Date) async -> [ModelInfo]
    func snapshot() -> [ModelInfo]  // last disk cache or fallbackChat as chat models
}
```

Disk file: Application Support/`Grok/models.json`. Refresh if `now - lastFetch > 6 hours` or empty. On failure, return last snapshot or fallback IDs as `.chat`.

Toolbar: `Picker` models (chat only), effort `Picker` from `EffortRules.allowed(for:)` (hidden if empty), `Toggle("Live search", isOn:)` bound to `conversation.searchEnabled`. Changes write through to SwiftData; they apply to the **next** send only (already true if `ChatSession` reads the conversation at send time).

Defaults for **new** chats: UserDefaults keys `defaultModelID`, `defaultEffort`, `defaultSearchEnabled`. Settings in Task 11; for now read with defaults `grok-4.6` / `high` / `false`.

- [ ] **Step 1: Failing cache tests** — parse+save+stale refresh; network throw → fallback.

- [ ] **Step 2: FAIL**

- [ ] **Step 3: Implement cache + toolbar**

- [ ] **Step 4: PASS + build**

- [ ] **Step 5: Commit**

```bash
git add Grok GrokTests
git commit -m "$(cat <<'EOF'
Add model catalog cache and the model/effort/search toolbar.

Catalog refresh is every six hours with a baked fallback. Effort options follow the spec per model.
EOF
)"
```

---

### Task 10: Attachments and Imagine

**Files:**
- Create: `Grok/Chat/AttachmentPrep.swift`, `Grok/UI/ImagineOptions.swift`
- Modify: `ComposerView`, `ChatSession`, `MessageBubbleView`, `XAIClient`
- Test: `GrokTests/AttachmentPrepTests.swift`, `GrokTests/ImageBodyTests.swift`, extend `ChatSessionTests` with an Imagine path

**Interfaces:**

```swift
enum ComposerMode: Sendable { case chat, imagine }

struct ImagineOptions: Equatable, Sendable {
    var aspectRatio: String  // 1:1, 16:9, 9:16
    var count: Int           // 1...4
    var modelID: String      // grok-imagine-image
}

enum AttachmentPrep {
    static let maxImageBytes = 20 * 1024 * 1024
    static let maxTextBytes = 1 * 1024 * 1024
    static func classify(url: URL, uti: String) -> AttachmentKind
    static func validate(url: URL, kind: AttachmentKind, fileSize: Int) -> String? // nil ok, else composer error
    static func downscaleImageData(_ data: Data, maxLongEdge: CGFloat = 2048) -> Data
    static func extractPDFText(from data: Data) -> String?
}
```

**Tests:**
- `.png` → image; `.txt` → text; `.pdf` → pdf; `.zip` → other (validate returns a reason)
- fileSize `> maxImageBytes` → error string
- PDF extract: a tiny hand-made PDF Data if practical; if PDFKit needs a fixture file, add `GrokTests/Fixtures/hello.pdf`. If extract returns nil, ChatSession extra part is `Attached file: name.pdf (could not extract text)`
- Imagine `ChatSession.imagine(conversation:prompt:options:)` persists user, assistant streaming “Generating image…”, writes `b64_json` to AttachmentStore, sets `generatedImages`, complete. Failure → assistant error.

Composer: paperclip `NSOpenPanel`; drag-and-drop `onDrop` of `public.file-url`; Chat vs Imagine segmented control; Imagine popover for aspect + count. Send disabled in Imagine mode when prompt empty.

Images in chat mode: store copy, pass `imageDataURLs` into `ChatTurnInput`.

- [ ] **Step 1: Write failing tests**

- [ ] **Step 2: FAIL**

- [ ] **Step 3: Implement**

- [ ] **Step 4: PASS + build**

- [ ] **Step 5: Commit**

```bash
git add Grok GrokTests
git commit -m "$(cat <<'EOF'
Add file attachments and Grok Imagine generation.

Images are downscaled and copied into the app container. Imagine writes b64 images onto the assistant message.
EOF
)"
```

---

### Task 11: Settings, errors polish, About, release script

**Files:**
- Create: `Grok/UI/SettingsView.swift`, `Grok/App/AboutView.swift`, `scripts/release.sh`
- Modify: `GrokApp.swift` commands (`⌘,` is automatic via Settings scene), AuthGate copy for `notEntitled`, ChatSession 429 → Retry message including retry-after
- Test: extend `AuthServiceTests` / `ChatSessionTests` if 429 mapping is not covered — add `ChatSessionTests.rateLimitedSurfacesRetryAfter`

**Interfaces:**
- Settings: account (email, kind, Sign out), credential switch (Authenticate / paste API key), default model/effort/search for new chats, appearance `AppStorage("appearance")` with `.preferredColorScheme`
- About: `AppIdentity.unaffiliatedDisclaimer`
- `scripts/release.sh`: `xcodegen generate`, `xcodebuild -scheme Grok -configuration Release -archivePath build/Grok.xcarchive archive`, `xcodebuild -exportArchive` **or** document `notarytool` with `echo "Set APPLE_TEAM_ID and Developer ID cert"` and `exit 1` if missing. Do not fake notarization.

429 test: MockHTTP stream/perform returns status 429 with header `Retry-After: 7` → assistant error text contains `7`.

- [ ] **Step 1: Write the 429 failing test**

- [ ] **Step 2: FAIL**

- [ ] **Step 3: Implement Settings, About, 429 mapping, release script**

- [ ] **Step 4: Full test suite + release script `--help` or dry-run path exits 0 when `DRY_RUN=1`

```bash
xcodebuild -scheme Grok -destination 'platform=macOS,arch=arm64' test
DRY_RUN=1 bash scripts/release.sh
```

- [ ] **Step 5: Commit**

```bash
git add Grok GrokTests scripts
git commit -m "$(cat <<'EOF'
Add Settings, About disclaimer, and a notarized-release script stub.

Appearance and new-chat defaults live in Settings. Notarization still requires a Developer ID.
EOF
)"
```

---

## Self-review

**Spec coverage**

| Spec section | Task |
|---|---|
| App identity, MIT, disclaimer, macOS 15, no sandbox | 1, 11 |
| Auth gate, PKCE loopback, device-code, API key, Keychain, refresh, sign-out, 403 entitlement | 2, 3, 4, 7 |
| SwiftData schema, titles, attachment files | 5, 10 |
| Responses API, effort table, search tools, include fields, no store_messages | 6, 7 |
| Streaming events, unknown ignored | 6 |
| Chat UI, markdown, Enter/Shift+Enter, Esc, toolbar | 8, 9 |
| Attachments + Imagine | 10 |
| Context trim | 7 |
| ToolSurface empty | 7 |
| Settings, About, release script | 11 |
| Tests, no live xAI in CI | all |
| v2 marketplace | not in this plan (correct) |

**Type names used throughout:** `AuthError`, `AuthKind`, `TokenSet`, `SecretStore`, `HTTPPerforming`, `OAuthClient`, `AuthService`, `Effort`, `ModelInfo`, `ModelCatalog`, `EffortRules`, `ResponsesBody`, `ImageBody`, `XAIClient`, `StreamEvent`, `StreamingEngine`, `ChatTurnInput`, `ChatSession`, `ToolSurface`, `ConversationStore`, `AttachmentStore`, `ConversationTitle`, `AppIdentity`, `BrowserOAuthLogin`.

**Not in v1 plan:** connectors, voice, video, iCloud, App Store, syntax highlighter, Graphite PRs.
