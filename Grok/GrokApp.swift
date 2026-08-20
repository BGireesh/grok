import SwiftUI

@main
struct GrokApp: App {
    var body: some Scene {
        WindowGroup {
            Text(AppIdentity.displayName)
                .frame(minWidth: 960, minHeight: 640)
        }
        .windowResizability(.contentMinSize)
        .commands {
            CommandGroup(replacing: .appInfo) {
                Button("About Grok") {}
            }
        }
    }
}
