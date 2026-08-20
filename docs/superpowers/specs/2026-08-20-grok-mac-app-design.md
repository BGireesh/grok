# Grok for macOS — v1 Design

**Date:** 2026-08-20
**Status:** Approved in conversation; awaiting spec review
**License:** MIT
**App name:** Grok
**Bundle ID:** `com.gireeshb.Grok`

Unofficial, open-source native Mac client for Grok. Not affiliated with xAI. The About panel and README must say so.

This spec covers **v1 only**. Connectors / MCP marketplace is **v2** and is out of scope except for the `ToolSurface` extension point.

---

## 1. Goal

Ship a Claude Desktop–like Mac app: launch → Authenticate in the browser (or paste an API key) → stream chats with model, effort, live web/X search, file/image attachments, and Grok Imagine.

Success is a notarized GitHub `.dmg` that you can use daily. It is not feature-parity with grok.com.

## 2. Non-goals (v1)

- Connectors marketplace, local MCP, client-side tools beyond xAI server tools
- Voice, Imagine **video**, projects, artifacts, chat search, iCloud, App Store
- Any backend we operate
- Telemetry / crash reporters that upload prompts
- Syntax-highlighter dependency (monospaced code + copy is enough)

## 3. Key decisions

| Decision | Choice | Why |
|---|---|---|
| v1 scope | Chat-first | Marketplace is useless without a working chat/tool loop |
| UI | Native SwiftUI, no WebView transcript | Matches “Swift app”; cleanest path to v2 MCP |
| Transport | xAI **Responses API** (`POST /v1/responses`) | Live search and reasoning live here; Chat Completions live search is deprecated |
| Auth | Loopback PKCE OAuth + device-code fallback + API key | Requested browser login; API key is the official, reliable path |
| OAuth client | xAI public Grok Build client | Same client OpenClaw / Grok CLI / pi use. Consent may say “Grok Build” |
| Data | SwiftData + app-container files; no CloudKit | Local-only Claude Desktop analog |
| History | Client-owned thread; do **not** set `store_messages` | We own deletion and privacy |
| Distribution | Developer ID + notarized GitHub releases | App Store sandbox would break v2 local MCP |
| Name | **Grok** | Explicit product request. Disclaimer in About + README |
| Platform | macOS 15+, arm64-first | SwiftUI/Observation; universal binary is a later packaging step |
| Install | GitHub `.dmg` | Not App Store in v1 |

---

## 4. Architecture

Local-only process. Tokens in Keychain. Conversations on disk. HTTPS to xAI only.

```
Grok.app (SwiftUI, macOS 15+)
├─ AuthGate
└─ MainSplit
   ├─ Sidebar          conversations, new chat, account
   └─ ChatThread
      ├─ Toolbar       model, effort, live search, title
      ├─ Transcript    markdown, thinking, citations, images
      └─ Composer      chat | imagine, attachments

Services
├─ AuthService         OAuth + API key, Keychain, refresh
├─ XAIClient           Responses, models, image generations
├─ StreamingEngine     SSE → typed events
├─ ConversationStore   SwiftData
├─ AttachmentStore     Application Support copies
├─ ChatSession         one in-flight turn
└─ ToolSurface         protocol; unused by product features in v1
```

Rules:

- Views do not call `URLSession`. They bind to `ChatSession` / `AuthService`.
- `XAIClient` never reads Keychain. It receives a bearer from `AuthService.accessToken()`.
- `ChatSession` is the only type that maps client errors onto message status.
- One main window. Settings is a separate window (`⌘,`).

### 4.1 Module responsibilities

| Module | Does | Depends on |
|---|---|---|
| `AuthService` | Login, refresh, sign-out, active credential | Keychain, `OAuthClient` |
| `OAuthClient` | PKCE loopback, device-code, token exchange, revoke, userinfo | `auth.x.ai` |
| `XAIClient` | Typed HTTP: models, responses, images | Bearer string |
| `StreamingEngine` | Parse SSE bytes into events | none |
| `ConversationStore` | CRUD conversations/messages | SwiftData |
| `AttachmentStore` | Copy/delete files under Application Support | FileManager |
| `ChatSession` | Send, stream, persist, cancel, retry | `AuthService`, `XAIClient`, `StreamingEngine`, stores, optional `ToolSurface` |
| `ToolSurface` | Future client tools (`name`, `schema`, `call`) | none in v1 |

---

## 5. Auth

### 5.1 Sign-in UI

Cold launch with no credentials: full-window gate.

- Primary: **Authenticate** — opens the system browser
- Secondary: **Use API key** — sheet, paste `xai-…`, Save
- Footer: unofficial client, not affiliated with xAI

After a working credential, skip the gate until Sign out.

Settings can switch active credential kind, re-authenticate, or sign out.

### 5.2 Credential model

Exactly one **active** credential:

| Kind | Storage (Keychain, this-device) |
|---|---|
| OAuth | access token, refresh token, expiry, token type, scopes |
| API key | `xai-…` string |

`AuthService.accessToken()`:

1. If active kind is API key → return it.
2. If OAuth and access token expires in < 60s → refresh, then return.
3. If refresh fails with `invalid_grant` / terminal 4xx → clear session, throw `AuthError.signedOut`.

### 5.3 OAuth discovery

Read (and pin as defaults) `https://auth.x.ai/.well-known/openid-configuration`:

| Field | Value |
|---|---|
| issuer | `https://auth.x.ai` |
| authorization_endpoint | `https://auth.x.ai/oauth2/authorize` |
| token_endpoint | `https://auth.x.ai/oauth2/token` |
| device_authorization_endpoint | `https://auth.x.ai/oauth2/device/code` |
| revocation_endpoint | `https://auth.x.ai/oauth2/revoke` |
| userinfo_endpoint | `https://auth.x.ai/oauth2/userinfo` |
| code_challenge_methods | `S256` |
| grant_types | `authorization_code`, `refresh_token`, device_code |
| token_endpoint_auth_methods | includes `none` (public client) |

**Public client ID:** `b1a00492-073a-47ea-816f-4c329264a828` (Grok Build). Consent may show “Grok Build”. Document this on the sign-in screen in small print.

**Scopes (v1):** `openid offline_access api:access grok-cli:access`

If xAI rejects that set, drop `api:access` first, then retry; do not silently request extra scopes (`conversations:*`, `workspaces:*`, `grok-plugins:access`).

### 5.4 Loopback PKCE (default)

Claude Desktop–like: click Authenticate → browser → bounce back.

1. Generate `state`, `nonce`, PKCE S256 verifier/challenge.
2. Bind `http://127.0.0.1:<ephemeral-port>/callback` (IPv4 loopback only).
3. Open the authorize URL with:
   - `response_type=code`
   - `client_id` as above
   - `redirect_uri` = the loopback URL
   - `scope` as above
   - `code_challenge`, `code_challenge_method=S256`
   - `state`, `nonce`
   - `plan=generic` (required for this public client’s loopback)
4. Accept **one** HTTP request. Require matching `state`. Then close the listener.
5. Timeout ~5 minutes. Cancel stops the listener and does not exchange a code.
6. POST token: `grant_type=authorization_code`, `code`, `redirect_uri`, `code_verifier`, `client_id`. No client secret.
7. Store tokens in Keychain. GET userinfo for sidebar name/email.

PKCE verifier stays in memory for that attempt only. Never log tokens, codes, or `code=` query strings.

### 5.5 Device-code fallback

If the loopback port cannot bind, or the browser never returns:

1. POST device authorization endpoint.
2. Sheet: verification URL + user code; open `https://accounts.x.ai/oauth2/device` (or the URL xAI returns).
3. Poll token endpoint at the server-provided interval until approved, denied, or expired.
4. Same Keychain write as PKCE.

### 5.6 API key fallback

Paste in the gate or Settings. Validate with `GET /v1/models`. On 401, reject the key before saving as active. On success, set active kind to API key.

### 5.7 Sign out

1. If OAuth: POST revoke with refresh token when present; ignore revoke network errors.
2. Delete Keychain items.
3. Return to AuthGate. Do **not** delete SwiftData conversations.

### 5.8 Known xAI behavior

OAuth login can succeed and inference can still return **403** (tier / allowlist). Treat this as `AuthError.notEntitled`, not a bad token. UI: “Sign-in worked, but this account cannot use the API this way. Use an API key from console.x.ai.”

---

## 6. Data

SwiftData. Store URL: Application Support/`Grok/` (or the container equivalent). No CloudKit.

### 6.1 Schema

**Conversation**

- `id: UUID`
- `title: String`
- `createdAt`, `updatedAt: Date`
- `modelID: String`
- `effort: Effort?` (nil = omit from request)
- `searchEnabled: Bool`
- `messages: [Message]`

**Message**

- `id: UUID`
- `role: user | assistant | system`
- `createdAt: Date`
- `status: streaming | complete | error | cancelled`
- `text: String`
- `reasoning: String?`
- `citations: [String]` (URLs)
- `errorMessage: String?`
- `attachments: [Attachment]`
- `generatedImages: [Attachment]`
- `encryptedReasoning: Data?` (opaque xAI blob when provided; replay on later turns)

**Attachment**

- `id: UUID`
- `filename: String`
- `uti: String`
- `byteSize: Int`
- `relativePath: String` (under Application Support)
- `kind: image | pdf | text | other`

### 6.2 Files

`Application Support/Grok/attachments/{conversationID}/{attachmentID}`

- Copy in on add. Do not retain security-scoped bookmarks after a successful copy.
- Deleting a conversation deletes its files.
- Imagine outputs are `Attachment` rows on `generatedImages`.

### 6.3 Titles

Default title = first user line, truncated to ~60 graphemes, whitespace collapsed. User can rename from the toolbar or sidebar.

---

## 7. xAI API

Base: `https://api.x.ai/v1`
Auth: `Authorization: Bearer <token>`

| Call | Use |
|---|---|
| `GET /models` | Picker + Imagine model list |
| `POST /responses` stream | Chat, reasoning, live search |
| `POST /images/generations` | Imagine |
| `GET` userinfo on `auth.x.ai` | Account chip |

### 7.1 Models

Refresh on login and every 6 hours. Cache last payload on disk.

Fallback if the catalog request fails:

- Chat: `grok-4.6`, `grok-4.5`, `grok-4.3`, `grok-build-0.1`
- Imagine: `grok-imagine-image`

Default chat model: `grok-4.6` if present, else first chat-capable id.

Partition catalog: chat vs image (image ids contain `imagine-image` / reported image modality). Do not offer video models in v1.

### 7.2 Effort

Send as Responses `reasoning.effort` (not Chat Completions `reasoning_effort`).

| Model | Allowed | Default | Control |
|---|---|---|---|
| grok-4.6 | `low`, `medium`, `high`, `xhigh` | `high` | show all four |
| grok-4.5 | `low`, `medium`, `high` | `high` | hide xhigh |
| grok-4.3 | `none`, `low`, `medium`, `high` | `low` | show including none |
| others | — | — | hide effort; omit field |

Reasoning cannot be disabled on 4.5/4.6. Never send an effort the model rejects.

### 7.3 Chat request

`POST /v1/responses`

- `model`
- `stream: true`
- `input`: mapped thread (see 7.4)
- `reasoning.effort` when supported
- `tools`: `[{ "type": "web_search" }, { "type": "x_search" }]` iff `searchEnabled`
- `include`: always `reasoning.encrypted_content` so follow-up turns can replay reasoning. When search is on, also include the documented search-source field (`web_search_call.action.sources` or the current xAI equivalent) so citations and “Searching…” chips have data

Do **not** set `store_messages`.

### 7.4 Input mapping

Walk messages in order. Skip `status=error` assistant rows that have empty text.

- User text → `{ role: "user", content: [{ type: "input_text", text }] }`
- User images → additional `input_image` parts (data URL or base64; long edge ≤ 2048; 20 MB cap before encode)
- User text-like files → extra `input_text` part with filename header + contents (1 MB cap)
- User PDF → extracted text as `input_text`; if extract fails, a short note “Attached file: name.pdf (could not extract text)”
- Assistant text → `{ role: "assistant", content: [{ type: "output_text", text }] }` plus encrypted reasoning field when we have it

Exact part type names must follow current xAI Responses docs at implementation time; tests lock the encoder to fixtures.

### 7.5 Context trim

If estimated tokens exceed the model window, drop the oldest **completed** user+assistant **pairs**. Never drop the latest user turn. No `/responses/compact` in v1.

### 7.6 Imagine request

`POST /v1/images/generations`

- `model`: `grok-imagine-image` (quality model optional in UI later)
- `prompt`: composer text
- `n`: 1–4
- aspect ratio: `1:1`, `16:9`, `9:16`
- Prefer `b64_json` so we can write files without a second download. If xAI returns URLs, download then store.

Optional reference images in Imagine mode: pass through the documented edit/reference field when present; otherwise ignore extras rather than fail the text-to-image call.

---

## 8. Chat UI

### 8.1 Window

`NavigationSplitView`, min ~960×640.

**Sidebar (~260pt):** wordmark, **New Chat**, list (title + relative time, newest updated first), account chip (email/name, Sign out).

**Detail:** toolbar, transcript, composer.

Empty conversation: large composer + “Ask Grok”, not a blank pane.

Shortcuts: `⌘N` new chat, `⌘,` Settings, `Esc` stop generation.

### 8.2 Toolbar

| Control | Behavior |
|---|---|
| Title | Inline edit |
| Model | Cached catalog |
| Effort | Per §7.2 |
| Live search | Toggle; applies to **next** send |

Model / effort / search are stored on the `Conversation`. App-wide defaults in Settings apply to **new** chats only.

### 8.3 Transcript

Newest at bottom. Auto-scroll only if the user is already near the bottom.

- User: bubble + attachment chips/thumbnails
- Assistant: markdown (headings, lists, links, fenced code + copy). Native SwiftUI + Swift Markdown / `AttributedString`. No WKWebView
- Thinking: “Thinking…” while streaming; collapsed disclosure after complete
- Search: “Searching web / X…” chip during server tool calls; citation URL pills under the answer (open in browser)
- Imagine: image grid; click opens; context menu Save / Reveal in Finder
- Error: inline + **Retry**; keep partial text
- Streaming cursor on the last assistant bubble

### 8.4 Composer

- Multiline. **Enter** sends, **Shift+Enter** newline, **⌘Enter** sends
- Paperclip + drag-and-drop onto the window
- Send disabled when text empty **and** no attachments
- Stop replaces Send while streaming
- Mode: **Chat** (default) | **Imagine**
- Imagine popover: aspect ratio, count 1–4

One in-flight turn per conversation. Composer send is disabled while `streaming`.

### 8.5 Attachments (Chat mode)

Copied into the container first.

| Kind | Mapping |
|---|---|
| png/jpeg/webp/gif | `input_image` |
| txt/md/json/csv | inline text |
| pdf | local text extract or labeled note |
| other | reject in composer with a clear reason |

Caps: 20 MB / image; 1 MB / text file. Validate **before** persisting a user message.

### 8.6 Settings

Account, credential (OAuth vs API key), default model/effort/search, appearance (system / light / dark).

---

## 9. Turn loop (`ChatSession`)

### 9.1 Chat send

1. Persist user message + attachments.
2. Insert assistant message `status=streaming`.
3. Build Responses request from the thread.
4. `StreamingEngine` emits events on the main actor, coalesced (~30 Hz):
   - reasoning delta → `message.reasoning`
   - text delta → `message.text`
   - web_search / x_search calls → activity chip
   - citations → `message.citations`
   - encrypted reasoning → `message.encryptedReasoning`
   - completed → `status=complete`
   - terminal error → `status=error`
5. Persist on complete / error / cancel.

**Stop:** cancel `URLSession` task, `status=cancelled`, keep partial text.

**Retry:** new assistant message; previous error/cancelled row stays.

### 9.2 Imagine send

1. Persist user prompt (+ optional reference images).
2. Assistant `streaming` with “Generating image…”.
3. Image generations API.
4. Write files via `AttachmentStore`, set `generatedImages`, `status=complete`.

### 9.3 StreamingEngine

- Parse SSE `data:` JSON events.
- Ignore unknown event names (forward compatibility).
- Fail the turn only on a terminal error event or connection loss with no `completed`.
- Tests use golden fixtures; no live network.

---

## 10. Errors

Typed errors. No raw `URLError` strings in the UI.

| Case | UI / state |
|---|---|
| OAuth cancelled or timeout | Gate: “Sign-in was cancelled. Try again.” |
| Loopback bind fail | Device-code sheet |
| Refresh `invalid_grant` | Local sign-out → AuthGate. No retry loop |
| OAuth OK, inference 403 | `notEntitled` banner + API key CTA |
| 401 mid-stream | One refresh + one retry of the same request; then signed out |
| 429 | Keep partial; Retry; show retry-after if present |
| 5xx / drop | Partial text, `error`, Retry |
| Empty model list | Fallback catalog; Settings warning |
| Attachment invalid | Composer validation; no user message row |
| Imagine fail | Assistant `error` with xAI message when present |
| SwiftData / disk fail | Alert; don’t crash |

Stop is not an error (`cancelled`).

---

## 11. Security

- Keychain only for secrets. Never UserDefaults, never log files.
- Logs redact bearers, API keys, authorization codes, `code=` query params.
- Loopback: `127.0.0.1` only, one request, matching `state`, then close.
- Hardened runtime + notarization. Entitlements: outgoing network, Keychain (this app), user-selected file read (for the open panel).
- No prompt-uploading telemetry in v1.
- MIT `LICENSE`. About + README unaffiliated disclaimer.

---

## 12. Testing

Swift Testing (XCTest acceptable if the template is cleaner). No UI automation in v1. HTTP via `HTTPClient` protocol or `URLProtocol` stubs. **No live xAI calls in CI.**

Required coverage for code we touch:

- **AuthService / OAuthClient:** PKCE S256 shape; state mismatch rejected; code exchange; refresh skew; `invalid_grant` → signed out; API-key vs OAuth active kind; revoke best-effort
- **StreamingEngine:** fixtures for text, reasoning, citations, search chips, terminal error, unknown event ignored, cancel stops delivery
- **ChatSession:** persist user before network; one in-flight turn; stop → cancelled + partial; retry adds a new assistant message; tools only when search on; effort omitted when unsupported; trim never drops latest user turn
- **XAIClient encoder:** Responses body; Imagine body
- **ConversationStore:** create / rename / delete cascades files

**Manual smoke before calling v1 done:** browser Authenticate, streaming chat, search toggle, attach an image, Imagine one image, API-key path, sign out.

---

## 13. Project layout

```
Grok/
  Grok.xcodeproj
  Grok/                    app target
    App/                   GrokApp, window, AuthGate
    Auth/
    API/                   XAIClient, StreamingEngine, models
    Chat/                  ChatSession, ToolSurface
    Store/                 SwiftData + AttachmentStore
    UI/                    sidebar, transcript, composer, settings
    Resources/
  GrokTests/
  docs/superpowers/specs/
  scripts/release.sh       notarize + dmg (needs Developer ID)
  LICENSE                  MIT
  README.md
```

Scheme: `Grok`. CI: `xcodebuild test` on macOS GitHub runners when available. Notarization is documented, not faked, until a Developer ID exists.

---

## 14. v2 hook (do not build now)

`ToolSurface`:

```swift
protocol ToolSurface: Sendable {
    var tools: [ToolDefinition] { get }
    func call(_ name: String, arguments: Data) async throws -> Data
}
```

`ChatSession` accepts an optional list of client tools and, when present, includes them in Responses `tools` and executes `function_call` items. v1 passes `[]`. Cloudflare / HubSpot / Metabase / Datadog / Grafana marketplace is a later spec.

---

## 15. Implementation sequence

Incremental, each step testable:

1. Xcode project, MIT license, README disclaimer, empty window
2. AuthGate + Keychain + PKCE + device-code + API key
3. SwiftData sidebar (fake messages ok)
4. `XAIClient` + `StreamingEngine` + tests
5. `ChatSession` + composer + streaming markdown
6. Model / effort / search toolbar
7. Attachments
8. Imagine mode
9. Settings, errors polish, `scripts/release.sh`

---

## 16. Open questions (non-blocking)

These do not block implementation:

- Apple Developer Team ID / notarization cert (needed for public `.dmg`, not for day-to-day `xcodebuild`)
- GitHub org/repo name (folder is `grok`; default remote can wait)
- Whether to add Intel slice in the first notarized build (default: arm64-only)

---

## 17. Deferred to v2+

Connectors marketplace with OAuth/API-key per vendor, local MCP stdio, voice, Imagine video, projects, artifacts, iCloud, App Store, chat search, server-side context compact.
