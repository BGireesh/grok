import SwiftData
import SwiftUI

@main
struct GrokApp: App {
    @StateObject private var model = AppModel.live()

    var body: some Scene {
        WindowGroup {
            if model.auth.isAuthenticated {
                MainSplitView()
                    .environmentObject(model)
                    .environmentObject(model.chatSession)
                    .modelContainer(model.container)
            } else {
                AuthGateView()
                    .environmentObject(model)
            }
        }
        .defaultSize(width: 1100, height: 740)
        .windowResizability(.contentMinSize)
        Settings {
            SettingsPlaceholder()
                .environmentObject(model)
        }
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Grok") {}
            }
            CommandGroup(replacing: .newItem) {
                Button("New Chat") {
                    model.createChat()
                }
                .keyboardShortcut("n")
                .disabled(!model.auth.isAuthenticated)
            }
        }
    }
}

struct SettingsPlaceholder: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        Form {
            if model.auth.isAuthenticated {
                if let name = model.auth.userName, !name.isEmpty {
                    Text(name)
                }
                if let email = model.auth.userEmail, !email.isEmpty {
                    Text(email)
                        .foregroundStyle(.secondary)
                }
                Button("Sign out") {
                    Task { await model.signOut() }
                }
            } else {
                Text("Not signed in")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .frame(minWidth: 320, minHeight: 140)
        .padding()
    }
}
