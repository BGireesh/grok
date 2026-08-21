import Foundation

struct ConnectorField: Equatable, Sendable {
    var key: String
    var label: String
    var isSecret: Bool
    var header: String?
    var placeholder: String
}

struct ConnectorDefinition: Equatable, Sendable, Identifiable {
    var id: String
    var name: String
    var summary: String
    var defaultMCPURL: String
    var supportsOAuth: Bool
    var fields: [ConnectorField]
}

enum ConnectorCatalog {
    static let all: [ConnectorDefinition] = [
        ConnectorDefinition(
            id: "cloudflare",
            name: "Cloudflare",
            summary: "Workers, KV, R2, DNS, and account APIs.",
            defaultMCPURL: "https://mcp.cloudflare.com/mcp",
            supportsOAuth: true,
            fields: [
                ConnectorField(
                    key: "token",
                    label: "API token",
                    isSecret: true,
                    header: "Authorization",
                    placeholder: "Bearer token (optional if you use OAuth)"
                ),
            ]
        ),
        ConnectorDefinition(
            id: "hubspot",
            name: "HubSpot",
            summary: "CRM contacts, deals, and companies.",
            defaultMCPURL: "https://mcp.hubspot.com",
            supportsOAuth: true,
            fields: [
                ConnectorField(
                    key: "token",
                    label: "Private app token",
                    isSecret: true,
                    header: "Authorization",
                    placeholder: "pat-…"
                ),
            ]
        ),
        ConnectorDefinition(
            id: "datadog",
            name: "Datadog",
            summary: "Metrics, logs, monitors, and incidents.",
            defaultMCPURL: "https://mcp.datadoghq.com/api/unstable/mcp-server/mcp",
            supportsOAuth: true,
            fields: [
                ConnectorField(
                    key: "site",
                    label: "Site",
                    isSecret: false,
                    header: nil,
                    placeholder: "datadoghq.com"
                ),
                ConnectorField(
                    key: "apiKey",
                    label: "API key",
                    isSecret: true,
                    header: "DD-API-KEY",
                    placeholder: "API key"
                ),
                ConnectorField(
                    key: "appKey",
                    label: "Application key",
                    isSecret: true,
                    header: "DD-APPLICATION-KEY",
                    placeholder: "Application key"
                ),
            ]
        ),
        ConnectorDefinition(
            id: "grafana",
            name: "Grafana",
            summary: "Dashboards, Prometheus, Loki, and incidents.",
            defaultMCPURL: "https://mcp.grafana.com/mcp",
            supportsOAuth: true,
            fields: [
                ConnectorField(
                    key: "url",
                    label: "Grafana URL",
                    isSecret: false,
                    header: nil,
                    placeholder: "https://your-stack.grafana.net"
                ),
                ConnectorField(
                    key: "token",
                    label: "Service account token",
                    isSecret: true,
                    header: "Authorization",
                    placeholder: "glsa_…"
                ),
            ]
        ),
        ConnectorDefinition(
            id: "metabase",
            name: "Metabase",
            summary: "Questions, dashboards, and SQL queries.",
            defaultMCPURL: "",
            supportsOAuth: false,
            fields: [
                ConnectorField(
                    key: "url",
                    label: "Metabase URL",
                    isSecret: false,
                    header: nil,
                    placeholder: "https://metabase.example.com"
                ),
                ConnectorField(
                    key: "apiKey",
                    label: "API key",
                    isSecret: true,
                    header: "X-Api-Key",
                    placeholder: "mb_…"
                ),
            ]
        ),
    ]

    static func definition(id: String) -> ConnectorDefinition? {
        all.first { $0.id == id }
    }
}
