import SwiftUI

struct AboutView: View {
    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 12))
                    .foregroundStyle(Theme.iris)
                Text(AppIdentity.displayName)
                    .font(Theme.display(24))
                    .tracking(-0.5)
                    .foregroundStyle(Theme.ink)
            }
            if let version {
                Text(version)
                    .font(Theme.monoLabel)
                    .foregroundStyle(Theme.inkTertiary)
                    .padding(.top, 5)
            }
            Text(AppIdentity.unaffiliatedDisclaimer)
                .multilineTextAlignment(.center)
                .font(Theme.label)
                .foregroundStyle(Theme.inkSecondary)
                .textSelection(.enabled)
                .padding(.top, 14)
            Text("MIT License")
                .font(Theme.labelSmall)
                .foregroundStyle(Theme.inkFaint)
                .padding(.top, 6)
        }
        .padding(30)
        .frame(minWidth: 340)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var version: String? {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (short?, build?): return "\(short) (\(build))"
        case let (short?, nil): return short
        default: return nil
        }
    }
}
