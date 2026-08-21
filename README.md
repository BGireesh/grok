# Grok

Unofficial native macOS chat client for Grok. **Not affiliated with xAI.**

Requires **macOS 15+** (arm64-first). Licensed under the [MIT License](LICENSE).

OAuth may show **“Grok Build”** on the consent screen. That is the public xAI client this app uses; this project is still unofficial and not affiliated with xAI.

## Keyboard

Every action in the app has a key. One command registry
(`Grok/Commands/CommandRegistry.swift`) generates the menu bar, the ⌘K palette,
and the ⌘/ cheat sheet, so a shortcut cannot drift out of sync with what it does.

Press **⌘/** in the app for the live list. Press **⌘K** to search every command
by name.

| | |
|---|---|
| ⌘K | Command palette |
| ⌘P | Go to chat |
| ⌘/ | Keyboard shortcuts |
| ⌘N | New chat |
| ⌘R | Rename chat |
| ⌘⌫ | Delete chat |
| ⌘1…⌘9 | Jump to chat 1–9 |
| ⌥⌘↑ / ⌥⌘↓ | Previous / next chat |
| ⌘L | Focus composer |
| ⌘J | Browse messages |
| ⌘F | Find in chat |
| ⌘G / ⇧⌘G | Next / previous match |
| ⇧⌘↓ | Jump to latest |
| ⌘U | Attach files |
| ⌥⌘⌫ | Remove attachments |
| ⌥⌘M | Change model |
| ⌥⌘E | Cycle reasoning effort |
| ⇧⌘S | Toggle live search |
| ⇧⌘I | Toggle Imagine mode |
| ⌥⌘A / ⌥⌘N | Cycle image aspect ratio / count |
| ⇧⌘R | Regenerate reply |
| ⌘. | Stop streaming |
| ⇧⌘C | Copy last reply |
| ⇧⌘T | Copy transcript as Markdown |
| ⇧⌘E | Export as Markdown |
| ⌃⌘S | Toggle sidebar |
| ⇧⌘D | Cycle appearance |
| ⇧⌘L | Connectors |

### Browsing messages

Press **⎋** in the composer and the transcript takes the keyboard, so single
letters become navigation. **↩** or **⎋** hands it back.

| | |
|---|---|
| j / k (or ↓ / ↑) | Next / previous message |
| g / ⇧G | First / latest message |
| c | Copy message |
| y | Copy code blocks |
| t | Show or hide reasoning |
| o | Open first citation |
| v / s | View / save first image |
| r | Regenerate reply |
| e | Edit in composer |

Overlays share one contract: type to filter, ↑↓ to move, ↩ to run, ⎋ to close.

## Design

Replies are typeset as a document rather than chat bubbles — a fixed reading
measure, a serif face by default (switch it in Settings → General), and a mono
rail on the left carrying the prompt number or the stream state. Color is
reserved for state: **iris** for your own voice and focus, **amber** for
reasoning, **teal** for a live connection, **coral** for failure.

## Connectors

Sidebar **Connectors** (⇧⌘L) opens a marketplace for Cloudflare, HubSpot,
Datadog, Grafana, and Metabase. Connect with browser OAuth when the MCP server
supports it, or paste API keys. Tools are prefixed (`hubspot__…`) and called
from chat.

## Build

```bash
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -scheme Grok -destination 'platform=macOS,arch=arm64' -only-testing:GrokTests test
```

### Signing (optional, but stops repeated Keychain prompts)

The committed default is ad-hoc signing, so a fresh clone builds with no setup.
Ad-hoc signatures have a `cdhash`-based designated requirement that changes on
every build, so macOS re-asks for Keychain access each time — "Always Allow" is
stored against one specific binary, not the app.

To sign with a stable identity locally:

```bash
security find-identity -v -p codesigning   # copy the SHA-1
cp Local.xcconfig.example Local.xcconfig   # git-ignored; paste it in
xcodegen generate
```

The requirement then names the bundle id and certificate instead of a hash, so
one "Always Allow" lasts across rebuilds. Verify with:

```bash
codesign -d -r- <path to Grok.app> | grep designated
```
