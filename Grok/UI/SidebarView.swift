import SwiftUI

struct SidebarView: View {
    let conversations: [Conversation]
    @EnvironmentObject private var model: AppModel

    private static let relative: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        return formatter
    }()

    private var grouped: [(bucket: ConversationGrouping.Bucket, items: [Conversation])] {
        ConversationGrouping.group(conversations, now: Date()) { $0.updatedAt }
    }

    private var indexByID: [UUID: Int] {
        Dictionary(uniqueKeysWithValues: conversations.enumerated().map { ($0.element.id, $0.offset) })
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            header
            list
            Hairline()
            footer
        }
    }

    // MARK: Header

    private var header: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                Image(systemName: "diamond.fill")
                    .font(.system(size: 9))
                    .foregroundStyle(Theme.iris)
                Text(AppIdentity.displayName)
                    .font(Theme.display(15, .semibold))
                    .tracking(-0.2)
                    .foregroundStyle(Theme.ink)
                Spacer()
            }

            Button(action: model.newChat) {
                HStack(spacing: 7) {
                    Image(systemName: "plus")
                        .font(.system(size: 10, weight: .bold))
                    Text("New chat")
                        .font(Theme.labelLarge)
                    Spacer()
                    ShortcutHint(shortcut: Shortcut(.character("n")))
                }
                .foregroundStyle(Theme.ink)
                .padding(.horizontal, 9)
                .padding(.vertical, 6)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .fill(Theme.tint(Theme.iris, 0.12))
                        .overlay {
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .strokeBorder(Theme.tint(Theme.iris, 0.25), lineWidth: 1)
                        }
                }
            }
            .buttonStyle(.plain)

            Button {
                model.toggle(.quickSwitcher)
            } label: {
                HStack(spacing: 7) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 10, weight: .medium))
                    Text("Search chats")
                        .font(Theme.label)
                    Spacer()
                    ShortcutHint(shortcut: Shortcut(.character("p")))
                }
                .foregroundStyle(Theme.inkTertiary)
                .padding(.horizontal, 9)
                .padding(.vertical, 5)
                .background {
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(Theme.hairline, lineWidth: 1)
                }
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .padding(.bottom, 10)
    }

    // MARK: List

    private var list: some View {
        List(selection: $model.selectedConversationID) {
            ForEach(grouped, id: \.bucket.id) { section in
                Section {
                    ForEach(section.items, id: \.id) { conversation in
                        row(conversation)
                            .tag(conversation.id)
                            .contextMenu { menu(conversation) }
                    }
                } header: {
                    SectionLabel(text: section.bucket.title)
                        .padding(.top, 2)
                }
            }
        }
        .listStyle(.sidebar)
        .scrollContentBackground(.hidden)
    }

    private func row(_ conversation: Conversation) -> some View {
        SidebarRow(
            conversation: conversation,
            index: indexByID[conversation.id],
            timestamp: Self.relative.localizedString(for: conversation.updatedAt, relativeTo: Date())
        )
    }

    @ViewBuilder
    private func menu(_ conversation: Conversation) -> some View {
        Button("Open") { model.select(id: conversation.id) }
        Divider()
        Button("Rename…") {
            model.select(id: conversation.id)
            model.present(.rename)
        }
        Button("Copy as Markdown") {
            model.select(id: conversation.id)
            model.copyTranscript()
        }
        Button("Export as Markdown…") {
            model.select(id: conversation.id)
            model.exportTranscript()
        }
        Divider()
        Button("Delete", role: .destructive) {
            model.select(id: conversation.id)
            model.deleteSelectedChat()
        }
    }

    // MARK: Footer

    private var footer: some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                KeyedIconButton(
                    symbol: "puzzlepiece.extension",
                    help: "Connectors",
                    shortcut: Shortcut(.character("l"), [.command, .shift]),
                    isOn: connectedCount > 0
                ) {
                    model.showingMarketplace = true
                }
                if connectedCount > 0 {
                    Text("\(connectedCount)")
                        .font(Theme.monoSmall)
                        .foregroundStyle(Theme.teal)
                }
                Spacer()
                KeyedIconButton(
                    symbol: "keyboard",
                    help: "Keyboard shortcuts",
                    shortcut: Shortcut(.slash)
                ) {
                    model.toggle(.shortcuts)
                }
                SettingsLink {
                    Image(systemName: "gearshape")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Theme.inkSecondary)
                        .frame(width: 26, height: 22)
                }
                .buttonStyle(.plain)
                .help("Settings  ⌘,")
            }

            Menu {
                if let email = model.auth.userEmail, !email.isEmpty {
                    Text(email)
                }
                Divider()
                Button("Sign out") {
                    Task { await model.signOut() }
                }
            } label: {
                HStack(spacing: 8) {
                    Circle()
                        .fill(Theme.tint(Theme.iris, 0.2))
                        .frame(width: 22, height: 22)
                        .overlay {
                            Text(initial)
                                .font(Theme.monoSmall)
                                .foregroundStyle(Theme.iris)
                        }
                    VStack(alignment: .leading, spacing: 0) {
                        Text(primaryLabel)
                            .font(Theme.labelSmall)
                            .foregroundStyle(Theme.ink)
                            .lineLimit(1)
                        Text(model.auth.activeKind == .apiKey ? "API key" : "Signed in")
                            .font(Theme.monoSmall)
                            .foregroundStyle(Theme.inkTertiary)
                    }
                    Spacer(minLength: 0)
                }
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
    }

    private var connectedCount: Int {
        model.connectors.statuses.filter(\.isConnected).count
    }

    private var primaryLabel: String {
        let name = model.auth.userName?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !name.isEmpty { return name }
        let email = model.auth.userEmail?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return email.isEmpty ? "Account" : email
    }

    private var initial: String {
        String(primaryLabel.first.map(String.init)?.uppercased() ?? "G")
    }
}

private struct SidebarRow: View {
    let conversation: Conversation
    var index: Int?
    var timestamp: String

    @State private var hovering = false

    var body: some View {
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(conversation.title)
                    .font(Theme.labelLarge)
                    .lineLimit(1)
                HStack(spacing: 5) {
                    Text(timestamp)
                        .font(Theme.monoSmall)
                        .foregroundStyle(Theme.inkTertiary)
                    if conversation.searchEnabled {
                        Image(systemName: "globe")
                            .font(.system(size: 8))
                            .foregroundStyle(Theme.teal)
                    }
                    Text(conversation.modelID)
                        .font(Theme.monoSmall)
                        .foregroundStyle(Theme.inkFaint)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 4)
            if let index, index < 9, hovering {
                Keycap(glyph: "⌘")
                Keycap(glyph: "\(index + 1)")
            }
        }
        .padding(.vertical, 2)
        .onHover { hovering = $0 }
    }
}
