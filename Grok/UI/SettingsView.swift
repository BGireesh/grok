import SwiftUI

enum AppearanceSetting: String, CaseIterable, Identifiable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    var colorScheme: ColorScheme? {
        switch self {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }

    static func colorScheme(for raw: String) -> ColorScheme? {
        AppearanceSetting(rawValue: raw)?.colorScheme
    }
}

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        TabView {
            GeneralSettings()
                .tabItem { Label("General", systemImage: "gearshape") }
            ChatDefaultsSettings()
                .tabItem { Label("Chats", systemImage: "bubble.left.and.bubble.right") }
            AccountSettings()
                .tabItem { Label("Account", systemImage: "person.crop.circle") }
            ShortcutReference()
                .tabItem { Label("Shortcuts", systemImage: "keyboard") }
        }
        .frame(width: 560, height: 460)
    }
}

// MARK: - General

private struct GeneralSettings: View {
    @AppStorage("appearance") private var appearance = AppearanceSetting.system.rawValue
    @AppStorage(ReadingFont.storageKey) private var readingFontRaw = ReadingFont.serif.rawValue

    private var readingFont: ReadingFont { ReadingFont.resolve(readingFontRaw) }

    var body: some View {
        Form {
            Section("Appearance") {
                Picker("Theme", selection: $appearance) {
                    ForEach(AppearanceSetting.allCases) { setting in
                        Text(setting.title).tag(setting.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                LabeledContent("Cycle it anytime") {
                    ShortcutHint(shortcut: Shortcut(.character("d"), [.command, .shift]))
                }
            }

            Section("Reading") {
                Picker("Reply font", selection: $readingFontRaw) {
                    ForEach(ReadingFont.allCases) { font in
                        Text(font.title).tag(font.rawValue)
                    }
                }
                .pickerStyle(.segmented)
                VStack(alignment: .leading, spacing: 6) {
                    Text("The quick brown fox jumps over the lazy dog. `inline code` stays monospaced.")
                        .font(readingFont.body())
                        .foregroundStyle(Theme.ink)
                    Text("Replies are set at a fixed measure so long answers stay readable.")
                        .font(Theme.labelSmall)
                        .foregroundStyle(Theme.inkTertiary)
                }
                .padding(.vertical, 2)
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Chat defaults

private struct ChatDefaultsSettings: View {
    @EnvironmentObject private var model: AppModel
    @AppStorage(NewChatDefaults.modelIDKey) private var defaultModelID = "grok-4.6"
    @AppStorage(NewChatDefaults.effortKey) private var defaultEffortRaw = "high"
    @AppStorage(NewChatDefaults.searchEnabledKey) private var defaultSearchEnabled = false

    var body: some View {
        Form {
            Section("New chats start with") {
                Picker("Model", selection: $defaultModelID) {
                    ForEach(chatModels, id: \.id) { info in
                        Text(info.id).tag(info.id)
                    }
                }
                if !allowedEffort.isEmpty {
                    Picker("Reasoning effort", selection: $defaultEffortRaw) {
                        ForEach(allowedEffort, id: \.self) { effort in
                            Text(effort.label).tag(effort.rawValue)
                        }
                    }
                }
                Toggle("Live search", isOn: $defaultSearchEnabled)
                if catalogModels.isEmpty {
                    Text("Could not load the model list. Using the built-in fallback.")
                        .font(Theme.labelSmall)
                        .foregroundStyle(Theme.inkTertiary)
                }
                Text("Chats already open keep their own settings.")
                    .font(Theme.labelSmall)
                    .foregroundStyle(Theme.inkTertiary)
            }

            Section("Change them mid-chat") {
                LabeledContent("Switch model") {
                    ShortcutHint(shortcut: Shortcut(.character("m"), [.command, .option]))
                }
                LabeledContent("Cycle effort") {
                    ShortcutHint(shortcut: Shortcut(.character("e"), [.command, .option]))
                }
                LabeledContent("Toggle live search") {
                    ShortcutHint(shortcut: Shortcut(.character("s"), [.command, .shift]))
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            model.refreshCatalog()
            reconcileEffort(for: defaultModelID)
        }
        .onChange(of: defaultModelID) { _, newID in
            reconcileEffort(for: newID)
        }
    }

    private var catalogModels: [ModelInfo] {
        ModelCatalog.partition(model.catalog).chat
    }

    private var chatModels: [ModelInfo] {
        var chat = catalogModels
        if chat.isEmpty {
            chat = ModelCatalog.fallbackChat.map { ModelInfo(id: $0, kind: .chat) }
        }
        if !chat.contains(where: { $0.id == defaultModelID }) {
            chat.insert(ModelInfo(id: defaultModelID, kind: .chat), at: 0)
        }
        return chat
    }

    private var allowedEffort: [Effort] {
        EffortRules.allowed(for: defaultModelID)
    }

    private func reconcileEffort(for modelID: String) {
        let allowed = EffortRules.allowed(for: modelID)
        if allowed.isEmpty {
            defaultEffortRaw = ""
        } else if let current = Effort(rawValue: defaultEffortRaw), allowed.contains(current) {
            return
        } else if let fallback = EffortRules.default(for: modelID) {
            defaultEffortRaw = fallback.rawValue
        } else {
            defaultEffortRaw = ""
        }
    }
}

// MARK: - Account

private struct AccountSettings: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAPIKeySheet = false

    var body: some View {
        VStack(spacing: 0) {
            AppErrorBanner()
            Form {
                Section("Signed in as") {
                    if let name = model.auth.userName?.trimmingCharacters(in: .whitespacesAndNewlines),
                       !name.isEmpty
                    {
                        LabeledContent("Name") {
                            Text(name).foregroundStyle(Theme.inkSecondary).textSelection(.enabled)
                        }
                    }
                    LabeledContent("Email") {
                        Text(accountEmail).foregroundStyle(Theme.inkSecondary).textSelection(.enabled)
                    }
                    LabeledContent("Credential") {
                        Chip(text: kindLabel, symbol: "key")
                    }
                }

                Section("Credential") {
                    if model.isWaitingForSignIn {
                        HStack(spacing: 10) {
                            ProgressView().controlSize(.small)
                            Text("Waiting for the browser…").font(Theme.label)
                            Spacer()
                            Button("Cancel") { model.cancelAuthenticate() }
                                .keyboardShortcut(.cancelAction)
                        }
                    } else {
                        Button("Sign in with browser") { model.authenticateTapped() }
                        Button("Paste an API key…") { showingAPIKeySheet = true }
                    }
                    Text("Browser sign-in or an API key from console.x.ai. Either works.")
                        .font(Theme.labelSmall)
                        .foregroundStyle(Theme.inkTertiary)
                }

                Section("Connectors") {
                    LabeledContent("\(connectedCount) connected") {
                        Button("Open marketplace") { model.showingMarketplace = true }
                    }
                }

                if model.auth.isAuthenticated {
                    Section {
                        Button("Sign out", role: .destructive) {
                            Task { await model.signOut() }
                        }
                    }
                }
            }
            .formStyle(.grouped)
        }
        .sheet(isPresented: $showingAPIKeySheet) {
            APIKeyEntrySheet(title: "Paste API key", isPresented: $showingAPIKeySheet)
                .environmentObject(model)
        }
        .sheet(isPresented: $model.showingDeviceCodeSheet, onDismiss: {
            if model.isWaitingForSignIn && !model.auth.isAuthenticated {
                model.cancelAuthenticate()
            }
        }) {
            DeviceCodeSignInSheet()
                .environmentObject(model)
        }
    }

    private var connectedCount: Int {
        model.connectors.statuses.filter(\.isConnected).count
    }

    private var accountEmail: String {
        let email = model.auth.userEmail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !email.isEmpty { return email }
        return model.auth.isAuthenticated ? "—" : "Not signed in"
    }

    private var kindLabel: String {
        switch model.auth.activeKind {
        case .oauth: "OAuth"
        case .apiKey: "API key"
        case nil: "None"
        }
    }
}

// MARK: - Shortcut reference

private struct ShortcutReference: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                ForEach(CommandSection.allCases) { section in
                    let rows = model.commands.filter {
                        $0.section == section && $0.shortcut != nil && !$0.id.hasPrefix("go.chat.")
                    }
                    if !rows.isEmpty {
                        block(section.title, rows.map { ($0.title, $0.shortcut!) })
                    }
                }
                block(
                    "Browsing messages",
                    TranscriptKeyMap.all.map { ($0.label, $0.shortcut) }
                )
            }
            .padding(20)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func block(_ title: String, _ rows: [(String, Shortcut)]) -> some View {
        VStack(alignment: .leading, spacing: 7) {
            SectionLabel(text: title)
            ForEach(Array(rows.enumerated()), id: \.offset) { _, row in
                HStack {
                    Text(row.0)
                        .font(Theme.label)
                        .foregroundStyle(Theme.inkSecondary)
                    Spacer()
                    ShortcutHint(shortcut: row.1)
                }
            }
        }
    }
}
