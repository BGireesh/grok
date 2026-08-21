import SwiftUI

struct AuthGateView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAPIKeySheet = false

    var body: some View {
        HStack(spacing: 0) {
            panel
            Divider()
            marque
        }
        .frame(minWidth: 780, minHeight: 520)
        .background(Theme.base)
        .sheet(isPresented: $showingAPIKeySheet) {
            APIKeyEntrySheet(isPresented: $showingAPIKeySheet)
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

    private var panel: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 7) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 10))
                    .foregroundStyle(Theme.iris)
                Text(AppIdentity.displayName)
                    .font(Theme.display(15))
                    .foregroundStyle(Theme.ink)
            }
            Spacer()

            VStack(alignment: .leading, spacing: 8) {
                Text("Sign in")
                    .font(Theme.display(30))
                    .tracking(-0.8)
                    .foregroundStyle(Theme.ink)
                Text("Use your xAI account, or paste an API key from console.x.ai.")
                    .font(.system(size: 13.5))
                    .foregroundStyle(Theme.inkTertiary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            VStack(alignment: .leading, spacing: 10) {
                if model.isWaitingForSignIn {
                    HStack(spacing: 10) {
                        ProgressView().controlSize(.small)
                        Text("Waiting for the browser…")
                            .font(Theme.label)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    Button("Cancel") { model.cancelAuthenticate() }
                        .keyboardShortcut(.cancelAction)
                } else {
                    Button(action: model.authenticateTapped) {
                        HStack(spacing: 8) {
                            Text("Continue with browser")
                                .font(.system(size: 13, weight: .semibold))
                            Spacer()
                            Keycap(glyph: "↩", emphasized: true)
                        }
                        .foregroundStyle(.white)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: 320)
                        .background {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .fill(Theme.iris)
                        }
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(.defaultAction)

                    Button { showingAPIKeySheet = true } label: {
                        HStack(spacing: 8) {
                            Text("Use an API key")
                                .font(.system(size: 13, weight: .medium))
                            Spacer()
                            Keycap(glyph: "K")
                        }
                        .foregroundStyle(Theme.ink)
                        .padding(.horizontal, 14)
                        .padding(.vertical, 9)
                        .frame(maxWidth: 320)
                        .background {
                            RoundedRectangle(cornerRadius: 9, style: .continuous)
                                .strokeBorder(Theme.hairlineStrong, lineWidth: 1)
                        }
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut("k", modifiers: [])
                }

                if let message = model.errorMessage {
                    HStack(alignment: .top, spacing: 7) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.system(size: 10))
                        Text(message)
                            .font(Theme.labelSmall)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .foregroundStyle(Theme.coral)
                    .frame(maxWidth: 320, alignment: .leading)
                }
            }
            .padding(.top, 26)

            Spacer()

            VStack(alignment: .leading, spacing: 3) {
                Text(AppIdentity.unaffiliatedDisclaimer)
                Text("The consent screen may say “Grok Build”.")
            }
            .font(Theme.labelSmall)
            .foregroundStyle(Theme.inkFaint)
        }
        .padding(34)
        .frame(width: 400, alignment: .leading)
    }

    /// The right half states the app's thesis: this thing is driven by keys.
    private var marque: some View {
        VStack(alignment: .leading, spacing: 14) {
            Spacer()
            SectionLabel(text: "Built for the keyboard")
            VStack(alignment: .leading, spacing: 9) {
                row("Every command, searchable", Shortcut(.character("k")))
                row("Jump between chats", Shortcut(.character("p")))
                row("Browse replies, copy code", Shortcut(.escape, []))
                row("The whole map", Shortcut(.slash))
            }
            Spacer()
        }
        .padding(34)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
        .background(Theme.sunken)
    }

    private func row(_ label: String, _ shortcut: Shortcut) -> some View {
        HStack(spacing: 10) {
            ShortcutHint(shortcut: shortcut)
            Text(label)
                .font(Theme.label)
                .foregroundStyle(Theme.inkSecondary)
        }
    }
}

struct APIKeyEntrySheet: View {
    var title = "Use API key"
    @EnvironmentObject private var model: AppModel
    @Binding var isPresented: Bool
    @State private var apiKey = ""
    @State private var apiKeyError: String?
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(Theme.display(14))
                .foregroundStyle(Theme.ink)
            SecureField("xai-…", text: $apiKey)
                .textFieldStyle(.roundedBorder)
                .font(Theme.monoLabel)
                .focused($focused)
            if let apiKeyError {
                Text(apiKeyError)
                    .foregroundStyle(Theme.coral)
                    .font(Theme.labelSmall)
            }
            HStack {
                Spacer()
                Button("Cancel") { isPresented = false }
                    .keyboardShortcut(.cancelAction)
                Button("Save") { Task { await save() } }
                    .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 400)
        .onAppear { focused = true }
    }

    private func save() async {
        let key = apiKey.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            try await model.submitAPIKey(key)
            apiKey = ""
            apiKeyError = nil
            isPresented = false
        } catch AuthError.invalidAPIKey {
            apiKeyError = "That API key was rejected."
        } catch {
            apiKeyError = "Could not verify that API key."
        }
    }
}

struct AppErrorBanner: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAPIKeySheet = false

    private var message: String? {
        if let message = model.errorMessage, !message.isEmpty { return message }
        if let message = model.chatSession.errorMessage, !message.isEmpty { return message }
        return nil
    }

    private var showsAPIKeyCTA: Bool {
        model.showsAPIKeyCTA || model.chatSession.showsAPIKeyCTA
    }

    var body: some View {
        if let message {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.coral)
                    .padding(.top, 1)
                Text(message)
                    .font(Theme.label)
                    .foregroundStyle(Theme.ink)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if showsAPIKeyCTA {
                    Button("Use API key") { showingAPIKeySheet = true }
                        .buttonStyle(.plain)
                        .font(Theme.labelSmall)
                        .foregroundStyle(Theme.iris)
                }
                Button {
                    model.dismissPresentedError()
                } label: {
                    Image(systemName: "xmark")
                        .font(.system(size: 9, weight: .bold))
                        .foregroundStyle(Theme.inkTertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
            .background {
                RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                    .fill(Theme.tint(Theme.coral, 0.10))
                    .overlay {
                        RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                            .strokeBorder(Theme.tint(Theme.coral, 0.22), lineWidth: 1)
                    }
            }
            .padding(.horizontal, 12)
            .padding(.top, 8)
            .sheet(isPresented: $showingAPIKeySheet) {
                APIKeyEntrySheet(title: "Paste API key", isPresented: $showingAPIKeySheet)
                    .environmentObject(model)
            }
        }
    }
}

struct DeviceCodeSignInSheet: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 3) {
                Text("Finish in the browser")
                    .font(Theme.display(15))
                    .foregroundStyle(Theme.ink)
                Text("Enter this code on the xAI page that just opened.")
                    .font(Theme.labelSmall)
                    .foregroundStyle(Theme.inkTertiary)
            }
            Text(model.deviceUserCode ?? "")
                .font(Theme.mono(26, .medium))
                .tracking(4)
                .foregroundStyle(Theme.ink)
                .textSelection(.enabled)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 14)
                .background {
                    RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                        .fill(Theme.sunken)
                        .overlay {
                            RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
                                .strokeBorder(Theme.hairline, lineWidth: 1)
                        }
                }
            if let url = model.deviceVerificationURL {
                Text(url.absoluteString)
                    .font(Theme.monoSmall)
                    .foregroundStyle(Theme.inkTertiary)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Open in browser") { model.openDeviceVerificationURL() }
                Spacer()
                Button("Cancel") { model.cancelAuthenticate() }
                    .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
