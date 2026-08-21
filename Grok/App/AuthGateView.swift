import SwiftUI

struct AuthGateView: View {
    @EnvironmentObject private var model: AppModel
    @State private var showingAPIKeySheet = false

    var body: some View {
        VStack(spacing: 20) {
            Spacer()
            Text(AppIdentity.displayName)
                .font(.system(size: 36, weight: .semibold))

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
                .keyboardShortcut(.defaultAction)
                Button("Use API key") {
                    showingAPIKeySheet = true
                }
            }

            if let message = model.errorMessage {
                Text(message)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 420)
            }

            Spacer()
            VStack(spacing: 4) {
                Text(AppIdentity.unaffiliatedDisclaimer)
                Text("The browser may say Grok Build.")
            }
            .font(.caption)
            .foregroundStyle(.secondary)
            .multilineTextAlignment(.center)
            .padding(.bottom, 24)
        }
        .frame(minWidth: 640, minHeight: 480)
        .padding()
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
}

struct APIKeyEntrySheet: View {
    var title = "Use API key"
    @EnvironmentObject private var model: AppModel
    @Binding var isPresented: Bool
    @State private var apiKey = ""
    @State private var apiKeyError: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.headline)
            SecureField("xai-…", text: $apiKey)
            if let apiKeyError {
                Text(apiKeyError)
                    .foregroundStyle(.red)
                    .font(.caption)
            }
            HStack {
                Spacer()
                Button("Cancel") {
                    isPresented = false
                }
                .keyboardShortcut(.cancelAction)
                Button("Save") {
                    Task { await save() }
                }
                .disabled(apiKey.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 380)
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
            VStack(alignment: .leading, spacing: 8) {
                Text(message)
                    .foregroundStyle(.red)
                    .multilineTextAlignment(.leading)
                    .frame(maxWidth: .infinity, alignment: .leading)
                HStack {
                    if showsAPIKeyCTA {
                        Button("Use API key") {
                            showingAPIKeySheet = true
                        }
                    }
                    Button("Dismiss") {
                        model.dismissPresentedError()
                    }
                }
            }
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.red.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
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
        VStack(alignment: .leading, spacing: 12) {
            Text("Finish signing in")
                .font(.headline)
            Text("Enter this code in the browser:")
            Text(model.deviceUserCode ?? "")
                .font(.title2.monospaced())
                .textSelection(.enabled)
            if let url = model.deviceVerificationURL {
                Text(url.absoluteString)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
            HStack {
                Button("Open in Browser") {
                    model.openDeviceVerificationURL()
                }
                Spacer()
                Button("Cancel") {
                    model.cancelAuthenticate()
                }
                .keyboardShortcut(.cancelAction)
            }
        }
        .padding(20)
        .frame(width: 420)
    }
}
