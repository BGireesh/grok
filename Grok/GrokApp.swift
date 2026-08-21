import SwiftData
import SwiftUI

@main
struct GrokApp: App {
    @StateObject private var model = AppModel.live()
    @AppStorage("appearance") private var appearance = AppearanceSetting.system.rawValue

    var body: some Scene {
        WindowGroup {
            root
                .preferredColorScheme(AppearanceSetting.colorScheme(for: appearance))
        }
        .defaultSize(width: 1100, height: 740)
        .windowResizability(.contentMinSize)
        .commands {
            GrokCommands(model: model)
        }

        Window("About Grok", id: GrokCommands.aboutWindowID) {
            AboutView()
                .preferredColorScheme(AppearanceSetting.colorScheme(for: appearance))
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 380, height: 220)
        .defaultPosition(.center)

        Settings {
            SettingsView()
                .environmentObject(model)
                .preferredColorScheme(AppearanceSetting.colorScheme(for: appearance))
        }
    }

    @ViewBuilder
    private var root: some View {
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
}

private struct GrokCommands: Commands {
    static let aboutWindowID = "about"

    @Environment(\.openWindow) private var openWindow
    @ObservedObject var model: AppModel

    var body: some Commands {
        CommandGroup(replacing: .appInfo) {
            Button("About Grok") {
                openWindow(id: Self.aboutWindowID)
            }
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
