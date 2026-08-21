import SwiftUI

/// Shown while persisted credentials are being read. If macOS puts up a
/// Keychain authorization prompt, this view says so instead of looking frozen.
struct LaunchView: View {
    @State private var slow = false

    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 8) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.iris)
                Text(AppIdentity.displayName)
                    .font(Theme.display(17))
                    .tracking(-0.3)
                    .foregroundStyle(Theme.ink)
            }

            HStack(spacing: 8) {
                ProgressView().controlSize(.small)
                Text("Restoring your session")
                    .font(Theme.label)
                    .foregroundStyle(Theme.inkTertiary)
            }

            if slow {
                Text("If macOS asked for Keychain access, approve it to continue.")
                    .font(Theme.labelSmall)
                    .foregroundStyle(Theme.inkTertiary)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: 320)
                    .transition(.opacity)
            }
        }
        .frame(minWidth: 480, minHeight: 320)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.base)
        .task {
            try? await Task.sleep(for: .seconds(1.5))
            withAnimation(.easeOut(duration: 0.2)) { slow = true }
        }
    }
}
