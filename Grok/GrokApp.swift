import SwiftData
import SwiftUI

@main
struct GrokApp: App {
    @StateObject private var model = AppModel.live()
    @AppStorage("appearance") private var appearance = AppearanceSetting.system.rawValue

    var body: some Scene {
        WindowGroup {
            root
                .tint(Theme.iris)
                .preferredColorScheme(AppearanceSetting.colorScheme(for: appearance))
                .grokPersistenceAlert(model)
                .task { await model.start() }
        }
        .defaultSize(width: 1180, height: 780)
        .windowResizability(.contentMinSize)
        .commands {
            GrokCommands(model: model)
        }

        Window("About Grok", id: GrokCommands.aboutWindowID) {
            AboutView()
                .tint(Theme.iris)
                .preferredColorScheme(AppearanceSetting.colorScheme(for: appearance))
        }
        .windowResizability(.contentSize)
        .defaultSize(width: 380, height: 260)
        .defaultPosition(.center)

        Settings {
            SettingsView()
                .tint(Theme.iris)
                .environmentObject(model)
                .preferredColorScheme(AppearanceSetting.colorScheme(for: appearance))
                .grokPersistenceAlert(model)
        }
    }

    @ViewBuilder
    private var root: some View {
        if model.auth.isRestoring {
            LaunchView()
        } else if model.auth.isAuthenticated {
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

private extension View {
    func grokPersistenceAlert(_ model: AppModel) -> some View {
        alert(
            "Could not open the chat store",
            isPresented: Binding(
                get: { model.persistenceError != nil },
                set: { if !$0 { model.persistenceError = nil } }
            )
        ) {
            Button("OK", role: .cancel) { model.persistenceError = nil }
        } message: {
            Text(model.persistenceError ?? "")
        }
    }
}

/// The menu bar is generated from the same command registry that feeds ⌘K and
/// ⌘/, so a shortcut can never appear in one place and not the others.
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
            items(in: .chat)
        }

        // macOS would otherwise add Print (⌘P) and a Format menu (⌘U), both of
        // which this app has already claimed.
        CommandGroup(replacing: .printItem) {}
        CommandGroup(replacing: .textFormatting) {}

        CommandMenu("Session") {
            items(in: .session)
        }

        CommandMenu("Transcript") {
            items(in: .transcript)
        }

        CommandMenu("Go") {
            items(in: .navigate, excludingChatJumps: true)
            if !model.digests.isEmpty {
                Divider()
                jumpItems
            }
        }

        CommandGroup(replacing: .sidebar) {
            items(in: .view)
        }

        CommandGroup(after: .appSettings) {
            items(in: .account)
        }

        CommandGroup(replacing: .help) {
            Button("Keyboard Shortcuts") {
                model.present(.shortcuts)
            }
            .keyboardShortcut(Shortcut(.slash).keyboardShortcut)
        }
    }

    @ViewBuilder
    private func items(in section: CommandSection, excludingChatJumps: Bool = false) -> some View {
        ForEach(
            model.commands.filter {
                $0.section == section
                    && $0.belongsInMenuBar
                    && !(excludingChatJumps && $0.id.hasPrefix("go.chat."))
            }
        ) { command in
            menuButton(command)
        }
    }

    @ViewBuilder
    private var jumpItems: some View {
        ForEach(model.chatJumpCommands) { command in
            menuButton(command)
        }
    }

    @ViewBuilder
    private func menuButton(_ command: AppCommand) -> some View {
        if let shortcut = command.shortcut {
            Button(command.title, systemImage: command.symbol, action: command.run)
                .keyboardShortcut(shortcut.keyboardShortcut)
                .disabled(!command.isEnabled)
        } else {
            Button(command.title, systemImage: command.symbol, action: command.run)
                .disabled(!command.isEnabled)
        }
    }
}
