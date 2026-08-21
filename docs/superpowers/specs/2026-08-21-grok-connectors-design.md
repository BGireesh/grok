# Grok Connectors Marketplace — v2 Design

**Date:** 2026-08-21
**Branch:** `gireesh/connectors-marketplace` (from `staging`)
**Depends on:** v1 chat + `ToolSurface` hook

## Goal

A Connectors marketplace in the Mac app. Users connect Cloudflare, HubSpot, Metabase, Datadog, and Grafana. Connect uses OAuth in the browser when the MCP server supports it; otherwise API keys / tokens. Connected tools are available in chat via the xAI Responses function-calling loop.

## Non-goals

- Community MCP stdio marketplace / `npx` installers
- Arbitrary custom MCP URLs beyond per-connector override
- Voice, video, App Store

## Architecture

```
MarketplaceView → ConnectorManager
                    ├─ ConnectorCatalog (built-in 5)
                    ├─ ConnectorCredentialStore (Keychain)
                    └─ MCPClient (JSON-RPC HTTP)
                         └─ MCPToolProvider : ToolProviding
                              └─ ChatSession function-call loop
```

ChatSession takes a `ToolProviding` (v1 empty). At send time it snapshots `definitions()` into the Responses `tools` array as `{type:function,...}`. On `function_call` stream items it `call`s the provider and continues the turn (max 8 rounds).

## Catalog

| ID | Default MCP URL | Auth |
|---|---|---|
| cloudflare | `https://mcp.cloudflare.com/mcp` | OAuth (MCP discovery) or API token (`Authorization: Bearer`) |
| hubspot | `https://mcp.hubspot.com` | OAuth (MCP discovery) or private-app token |
| datadog | `https://mcp.datadoghq.com/api/unstable/mcp-server/mcp` | OAuth or `DD-API-KEY` + `DD-APPLICATION-KEY` (+ site) |
| grafana | `https://mcp.grafana.com/mcp` | OAuth or Grafana URL + service-account token |
| metabase | (user URL, default empty → `{base}/api` REST fallback) | Site URL + `X-Api-Key` |

MCP URL is always editable. Tool names sent to Grok are `{id}__{mcpToolName}` to avoid collisions.

## Auth

**OAuth:** On Connect, POST `initialize`/`tools/list`. On 401, discover `{origin}/.well-known/oauth-authorization-server` (and protected-resource metadata if present). Dynamic client registration when `registration_endpoint` exists (`token_endpoint_auth_method=none`). Loopback PKCE via existing `LoopbackServer`. Store tokens in Keychain under `connector.{id}.oauth`.

**API keys:** Sheet of secret fields. Stored in Keychain `connector.{id}.keys` JSON. Sent as HTTP headers on MCP requests.

Disconnect deletes that connector’s Keychain items and drops the session.

## UI

Sidebar **Connectors** opens a sheet: cards for the five, Connect / Disconnect, status, tool count. Connect sheet: MCP URL, OAuth button if applicable, API key fields, extra URL fields (Grafana/Metabase/Datadog site).

## Errors

MCP failures surface in the marketplace card and as `ChatSession.activityChip` / assistant error if a tool call fails mid-turn. A failed tool returns its error string as `function_call_output` so the model can recover; it does not abort the whole turn unless the transport dies.
