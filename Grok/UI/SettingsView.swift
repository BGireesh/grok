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
    @AppStorage(NewChatDefaults.modelIDKey) private var defaultModelID = "grok-4.6"
    @AppStorage(NewChatDefaults.effortKey) private var defaultEffortRaw = "high"
    @AppStorage(NewChatDefaults.searchEnabledKey) private var defaultSearchEnabled = false
    @AppStorage("appearance") private var appearance = AppearanceSetting.system.rawValue
    @State private var showingAPIKeySheet = false

    var body: some View {
        VStack(spacing: 0) {
            AppErrorBanner()
            Form {
                accountSection
                credentialSection
                defaultsSection
                appearanceSection
            }
            .formStyle(.grouped)
        }
        .frame(minWidth: 440, minHeight: 420)
        .onAppear {
            model.refreshCatalog()
            reconcileEffort(for: defaultModelID)
        }
        .onChange(of: defaultModelID) { _, newID in
            reconcileEffort(for: newID)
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

    private var accountSection: some View {
        Section("Account") {
            if let name = model.auth.userName?.trimmingCharacters(in: .whitespacesAndNewlines), !name.isEmpty {
                LabeledContent("Name") {
                    Text(name)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            }
            LabeledContent("Email") {
                Text(accountEmail)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            LabeledContent("Kind") {
                Text(kindLabel)
                    .foregroundStyle(.secondary)
            }
            if model.auth.isAuthenticated {
                Button("Sign out", role: .destructive) {
                    Task { await model.signOut() }
                }
            }
        }
    }

    private var credentialSection: some View {
        Section("Credential") {
            if model.isWaitingForSignIn {
                ProgressView("Waiting for sign-in…")
                Button("Cancel") {
                    model.cancelAuthenticate()
                }
                .keyboardShortcut(.cancelAction)
            } else {
                Button("Authenticate") {
                    model.authenticateTapped()
                }
                Button("Paste API key") {
                    showingAPIKeySheet = true
                }
            }
            Text("Switch between browser sign-in and an API key from console.x.ai.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var defaultsSection: some View {
        Section("New chats") {
            Picker("Model", selection: $defaultModelID) {
                ForEach(chatModels, id: \.id) { info in
                    Text(info.id).tag(info.id)
                }
            }
            if !allowedEffort.isEmpty {
                Picker("Effort", selection: $defaultEffortRaw) {
                    ForEach(allowedEffort, id: \.self) { effort in
                        Text(effortLabel(for: effort)).tag(effort.rawValue)
                    }
                }
            }
            Toggle("Live search", isOn: $defaultSearchEnabled)
            if chatModelsFromCatalog.isEmpty {
                Text("Could not load models. Using the fallback catalog.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Text("These defaults apply to new chats only.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var appearanceSection: some View {
        Section("Appearance") {
            Picker("Appearance", selection: $appearance) {
                ForEach(AppearanceSetting.allCases) { setting in
                    Text(setting.title).tag(setting.rawValue)
                }
            }
            .pickerStyle(.segmented)
        }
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
        case nil: "Not signed in"
        }
    }

    private var chatModelsFromCatalog: [ModelInfo] {
        ModelCatalog.partition(model.catalog).chat
    }

    private var chatModels: [ModelInfo] {
        var chat = chatModelsFromCatalog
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

    private func effortLabel(for effort: Effort) -> String {
        switch effort {
        case .none: "None"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "xHigh"
        }
    }
}
