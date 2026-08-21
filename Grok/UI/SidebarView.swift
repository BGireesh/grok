import SwiftUI

struct SidebarView: View {
    let conversations: [Conversation]
    @EnvironmentObject private var model: AppModel

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(AppIdentity.displayName)
                .font(.title2.weight(.semibold))
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 8)

            Button("New Chat") {
                model.createChat()
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 12)
            .padding(.bottom, 4)

            Button("Connectors") {
                model.showingMarketplace = true
            }
            .buttonStyle(.bordered)
            .padding(.horizontal, 12)
            .padding(.bottom, 8)

            List(conversations, id: \.id, selection: $model.selectedConversationID) { conversation in
                VStack(alignment: .leading, spacing: 2) {
                    Text(conversation.title)
                        .lineLimit(1)
                    Text(Self.relativeFormatter.localizedString(for: conversation.updatedAt, relativeTo: Date()))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .tag(conversation.id)
            }
            .listStyle(.sidebar)

            accountChip
        }
    }

    private var accountChip: some View {
        VStack(alignment: .leading, spacing: 4) {
            if let name = model.auth.userName, !name.isEmpty {
                Text(name)
                    .font(.headline)
                    .lineLimit(1)
            }
            if let email = model.auth.userEmail, !email.isEmpty {
                Text(email)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .textSelection(.enabled)
            }
            if accountFallbackVisible {
                Text(model.auth.activeKind == .apiKey ? "API key" : "Signed in")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Button("Sign out") {
                Task { await model.signOut() }
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
    }

    private var accountFallbackVisible: Bool {
        let name = model.auth.userName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let email = model.auth.userEmail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return name.isEmpty && email.isEmpty
    }
}
