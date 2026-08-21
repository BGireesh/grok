import SwiftUI

struct MarketplaceView: View {
    @EnvironmentObject private var connectors: ConnectorManager
    @State private var connecting: ConnectorDefinition?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Connectors")
                .font(.title2.weight(.semibold))
            Text("Connect tools so Grok can use Cloudflare, HubSpot, Datadog, Grafana, and Metabase in chat.")
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 240), spacing: 12)], spacing: 12) {
                    ForEach(connectors.statuses) { status in
                        ConnectorCard(status: status) {
                            connecting = status.definition
                        } disconnect: {
                            connectors.disconnect(id: status.id)
                        }
                    }
                }
                .padding(.bottom, 8)
            }
        }
        .padding(20)
        .frame(minWidth: 640, minHeight: 420)
        .sheet(item: $connecting) { definition in
            ConnectorConnectSheet(definition: definition)
                .environmentObject(connectors)
        }
        .onAppear {
            Task { await connectors.reloadTools() }
        }
    }
}

private struct ConnectorCard: View {
    var status: ConnectorStatus
    var connect: () -> Void
    var disconnect: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(status.definition.name)
                    .font(.headline)
                Spacer()
                Text(status.isConnected ? "Connected" : "Not connected")
                    .font(.caption)
                    .foregroundStyle(status.isConnected ? .green : .secondary)
            }
            Text(status.definition.summary)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if status.toolCount > 0 {
                Text("\(status.toolCount) tools")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            if let error = status.error, !error.isEmpty {
                Text(error)
                    .font(.caption)
                    .foregroundStyle(.red)
                    .lineLimit(3)
            }
            HStack {
                if status.isConnected {
                    Button("Disconnect", action: disconnect)
                }
                Button(status.isConnected ? "Reconfigure" : "Connect", action: connect)
            }
        }
        .padding(12)
        .background(.fill.quaternary, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

struct ConnectorConnectSheet: View {
    var definition: ConnectorDefinition
    @EnvironmentObject private var connectors: ConnectorManager
    @Environment(\.dismiss) private var dismiss
    @State private var mcpURL: String
    @State private var values: [String: String]

    init(definition: ConnectorDefinition) {
        self.definition = definition
        _mcpURL = State(initialValue: definition.defaultMCPURL)
        _values = State(initialValue: Dictionary(uniqueKeysWithValues: definition.fields.map { ($0.key, "") }))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Connect \(definition.name)")
                .font(.title3.weight(.semibold))
            TextField("MCP URL", text: $mcpURL)
                .textFieldStyle(.roundedBorder)
            ForEach(definition.fields, id: \.key) { field in
                VStack(alignment: .leading, spacing: 4) {
                    Text(field.label)
                        .font(.caption)
                    if field.isSecret {
                        SecureField(field.placeholder, text: binding(field.key))
                            .textFieldStyle(.roundedBorder)
                    } else {
                        TextField(field.placeholder, text: binding(field.key))
                            .textFieldStyle(.roundedBorder)
                    }
                }
            }
            if definition.supportsOAuth {
                Text("OAuth opens your browser. Use API keys if the server does not support OAuth.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button("Cancel") { dismiss() }
                Spacer()
                Button("Save API key") {
                    Task {
                        await connectors.connectWithKeys(id: definition.id, mcpURL: mcpURL, keys: values)
                        dismiss()
                    }
                }
                if definition.supportsOAuth {
                    Button("Authenticate") {
                        Task {
                            await connectors.connectWithOAuth(id: definition.id, mcpURL: mcpURL, keys: values)
                            dismiss()
                        }
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(20)
        .frame(minWidth: 420)
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(
            get: { values[key] ?? "" },
            set: { values[key] = $0 }
        )
    }
}


