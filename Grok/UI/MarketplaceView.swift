import SwiftUI

/// The connector marketplace. Arrow keys move, ↩ connects, ⎋ closes — the same
/// contract as every other list in the app.
struct MarketplaceView: View {
    @EnvironmentObject private var connectors: ConnectorManager
    @Environment(\.dismiss) private var dismiss
    @State private var selection: String?
    @State private var connecting: ConnectorDefinition?

    private var selected: ConnectorStatus? {
        connectors.statuses.first { $0.id == selection } ?? connectors.statuses.first
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Hairline()
            List(selection: $selection) {
                ForEach(connectors.statuses) { status in
                    ConnectorRow(status: status)
                        .tag(status.id)
                        .contextMenu {
                            Button(status.isConnected ? "Reconfigure…" : "Connect…") {
                                connecting = status.definition
                            }
                            if status.isConnected {
                                Button("Disconnect", role: .destructive) {
                                    connectors.disconnect(id: status.id)
                                }
                            }
                        }
                }
            }
            .listStyle(.inset)
            .scrollContentBackground(.hidden)
            Hairline()
            footer
        }
        .frame(width: 620, height: 480)
        .background(Theme.base)
        .sheet(item: $connecting) { definition in
            ConnectorConnectSheet(definition: definition)
                .environmentObject(connectors)
        }
        .onAppear {
            selection = selection ?? connectors.statuses.first?.id
            Task { await connectors.reloadTools() }
        }
        .onKeyPress(.return) {
            guard let selected else { return .ignored }
            connecting = selected.definition
            return .handled
        }
        .onKeyPress(.escape) {
            dismiss()
            return .handled
        }
        .onKeyPress(keys: [.delete], phases: .down) { press in
            guard press.modifiers.contains(.command),
                  let selected, selected.isConnected
            else { return .ignored }
            connectors.disconnect(id: selected.id)
            return .handled
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "puzzlepiece.extension.fill")
                    .foregroundStyle(Theme.iris)
                Text("Connectors")
                    .font(Theme.display(16))
                    .foregroundStyle(Theme.ink)
                Spacer()
                if connectors.isBusy {
                    ProgressView().controlSize(.small)
                }
                Chip(
                    text: "\(connectors.statuses.filter(\.isConnected).count) connected",
                    symbol: "checkmark.circle",
                    tone: Theme.teal,
                    filled: true
                )
            }
            Text("Give Grok tools it can call during a chat. Tools are prefixed by connector, like hubspot__search.")
                .font(Theme.labelSmall)
                .foregroundStyle(Theme.inkTertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
    }

    private var footer: some View {
        HStack(spacing: 10) {
            HStack(spacing: 4) {
                Keycap(glyph: "↩")
                Text("configure").font(Theme.labelSmall).foregroundStyle(Theme.inkTertiary)
            }
            HStack(spacing: 4) {
                Keycap(glyph: "⌘")
                Keycap(glyph: "⌫")
                Text("disconnect").font(Theme.labelSmall).foregroundStyle(Theme.inkTertiary)
            }
            HStack(spacing: 4) {
                Keycap(glyph: "↑")
                Keycap(glyph: "↓")
                Text("move").font(Theme.labelSmall).foregroundStyle(Theme.inkTertiary)
            }
            Spacer()
            if let selected, selected.isConnected {
                Button("Disconnect") { connectors.disconnect(id: selected.id) }
            }
            Button(selected?.isConnected == true ? "Reconfigure…" : "Connect…") {
                guard let selected else { return }
                connecting = selected.definition
            }
            .disabled(selected == nil)
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
        }
        .padding(14)
    }
}

private struct ConnectorRow: View {
    var status: ConnectorStatus

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            StatusDot(color: status.isConnected ? Theme.teal : Theme.inkFaint)
                .padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 7) {
                    Text(status.definition.name)
                        .font(Theme.labelLarge)
                    if status.toolCount > 0 {
                        Chip(text: "\(status.toolCount) tools", tone: Theme.inkTertiary)
                    }
                    if status.definition.supportsOAuth {
                        Chip(text: "oauth", tone: Theme.inkTertiary)
                    }
                }
                Text(status.definition.summary)
                    .font(Theme.labelSmall)
                    .foregroundStyle(Theme.inkTertiary)
                if let error = status.error, !error.isEmpty {
                    Text(error)
                        .font(Theme.labelSmall)
                        .foregroundStyle(Theme.coral)
                        .lineLimit(2)
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.vertical, 4)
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
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Connect \(definition.name)")
                    .font(Theme.display(15))
                    .foregroundStyle(Theme.ink)
                Text(definition.summary)
                    .font(Theme.labelSmall)
                    .foregroundStyle(Theme.inkTertiary)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionLabel(text: "MCP URL")
                TextField("https://…", text: $mcpURL)
                    .textFieldStyle(.roundedBorder)
                    .font(Theme.monoLabel)
            }

            ForEach(definition.fields, id: \.key) { field in
                VStack(alignment: .leading, spacing: 4) {
                    SectionLabel(text: field.label)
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
                Text("Browser sign-in opens in your default browser. Use an API key if the server does not support OAuth.")
                    .font(Theme.labelSmall)
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Spacer()
                Button("Save key") {
                    Task {
                        await connectors.connectWithKeys(id: definition.id, mcpURL: mcpURL, keys: values)
                        dismiss()
                    }
                }
                if definition.supportsOAuth {
                    Button("Sign in with browser") {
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
        .frame(width: 440)
    }

    private func binding(_ key: String) -> Binding<String> {
        Binding(
            get: { values[key] ?? "" },
            set: { values[key] = $0 }
        )
    }
}
