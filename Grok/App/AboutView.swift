import SwiftUI

struct AboutView: View {
    var body: some View {
        VStack(spacing: 14) {
            Text(AppIdentity.displayName)
                .font(.system(size: 28, weight: .semibold))
            if let version {
                Text("Version \(version)")
                    .foregroundStyle(.secondary)
            }
            Text(AppIdentity.unaffiliatedDisclaimer)
                .multilineTextAlignment(.center)
                .foregroundStyle(.secondary)
                .textSelection(.enabled)
            Text("MIT License")
                .font(.caption)
                .foregroundStyle(.tertiary)
        }
        .padding(28)
        .frame(minWidth: 340)
        .fixedSize(horizontal: false, vertical: true)
    }

    private var version: String? {
        let info = Bundle.main.infoDictionary
        let short = info?["CFBundleShortVersionString"] as? String
        let build = info?["CFBundleVersion"] as? String
        switch (short, build) {
        case let (short?, build?):
            return "\(short) (\(build))"
        case let (short?, nil):
            return short
        default:
            return nil
        }
    }
}
