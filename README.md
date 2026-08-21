# Grok

Unofficial native macOS chat client for Grok. **Not affiliated with xAI.**

Requires **macOS 15+** (arm64-first). Licensed under the [MIT License](LICENSE).

OAuth may show **“Grok Build”** on the consent screen. That is the public xAI client this app uses; this project is still unofficial and not affiliated with xAI.

## Connectors

Sidebar **Connectors** opens a marketplace for Cloudflare, HubSpot, Datadog, Grafana, and Metabase. Connect with browser OAuth when the MCP server supports it, or paste API keys. Tools are prefixed (`hubspot__…`) and called from chat.

## Build

```bash
command -v xcodegen >/dev/null || brew install xcodegen
xcodegen generate
xcodebuild -scheme Grok -destination 'platform=macOS,arch=arm64' -only-testing:GrokTests test
```
