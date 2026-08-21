import SwiftUI

/// Hosts whichever keyboard overlay is open. Exactly one at a time.
struct OverlayHost: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        ZStack {
            switch model.overlay {
            case .commandPalette:
                CommandPaletteOverlay()
            case .quickSwitcher:
                QuickSwitcherOverlay()
            case .modelPicker:
                ModelPickerOverlay()
            case .rename:
                RenameOverlay()
            case .shortcuts:
                ShortcutsOverlay()
            case nil:
                EmptyView()
            }
        }
        .animation(.easeOut(duration: 0.14), value: model.overlay)
        .background {
            // Panels without a focused field (the cheat sheet) still need ⎋.
            LocalKeyMonitor(isActive: model.overlay != nil) { stroke in
                guard stroke.token == .escape else { return false }
                model.dismissOverlay()
                return true
            }
        }
    }
}

// MARK: - Command palette

struct CommandPaletteOverlay: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""

    private static let order: [CommandSection] = [
        .chat, .session, .transcript, .navigate, .view, .account,
    ]

    var body: some View {
        PalettePanel(
            placeholder: "Run a command…",
            prefixSymbol: "command",
            query: $query,
            items: items,
            emptyMessage: "No command matches “\(query)”.",
            footer: [("run", ["↩"]), ("move", ["↑", "↓"]), ("close", ["esc"])],
            onDismiss: model.dismissOverlay
        )
    }

    private var items: [PaletteItem] {
        let all = model.commands
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty {
            return Self.order.flatMap { section in
                all.filter { $0.section == section }.map { item(for: $0, matches: []) }
            }
        }
        let scored = all.compactMap { command -> (AppCommand, FuzzyMatch.Result)? in
            guard let hit = FuzzyMatch.score(query: trimmed, candidate: command.title)
                ?? FuzzyMatch.score(query: trimmed, candidate: command.searchText).map({
                    FuzzyMatch.Result(score: $0.score / 3, matched: [])
                })
            else { return nil }
            return (command, hit)
        }
        return scored
            .sorted { left, right in
                if left.1.score != right.1.score { return left.1.score > right.1.score }
                return left.0.title < right.0.title
            }
            .map { item(for: $0.0, matches: $0.1.matched) }
    }

    private func item(for command: AppCommand, matches: [Int]) -> PaletteItem {
        PaletteItem(
            id: command.id,
            title: command.title,
            titleMatches: matches,
            subtitle: command.subtitle,
            symbol: command.symbol,
            trailing: command.shortcut.map { .shortcut($0) } ?? .none,
            section: query.trimmingCharacters(in: .whitespaces).isEmpty ? command.section.title : nil,
            isEnabled: command.isEnabled,
            run: command.run
        )
    }
}

// MARK: - Chat switcher

struct QuickSwitcherOverlay: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""

    var body: some View {
        PalettePanel(
            placeholder: "Go to chat…",
            prefixSymbol: "arrow.left.arrow.right",
            query: $query,
            items: items,
            emptyMessage: "No chat matches “\(query)”.",
            footer: [("open", ["↩"]), ("move", ["↑", "↓"]), ("close", ["esc"])],
            onDismiss: model.dismissOverlay
        )
    }

    private var items: [PaletteItem] {
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let source: [(ConversationDigest, [Int], Int)]
        if trimmed.isEmpty {
            source = model.digests.enumerated().map { ($0.element, [], $0.offset) }
        } else {
            // A title hit outranks a body hit; ties keep recency order.
            source = model.digests.enumerated()
                .compactMap { offset, digest -> (ConversationDigest, [Int], Int, Int)? in
                    if let hit = FuzzyMatch.score(query: trimmed, candidate: digest.title) {
                        return (digest, hit.matched, offset, hit.score)
                    }
                    if let hit = FuzzyMatch.score(query: trimmed, candidate: digest.preview) {
                        return (digest, [], offset, hit.score / 4)
                    }
                    return nil
                }
                .sorted { $0.3 == $1.3 ? $0.2 < $1.2 : $0.3 > $1.3 }
                .map { ($0.0, $0.1, $0.2) }
        }
        return source.map { digest, matches, offset in
            PaletteItem(
                id: digest.id.uuidString,
                title: digest.title,
                titleMatches: matches,
                subtitle: digest.preview.isEmpty ? "No messages yet" : digest.preview,
                symbol: digest.id == model.selectedDigest?.id ? "bubble.left.fill" : "bubble.left",
                trailing: offset < 9 && trimmed.isEmpty
                    ? .shortcut(Shortcut(.digit(offset + 1)))
                    : .chips([digest.modelID]),
                run: { model.select(id: digest.id) }
            )
        }
    }
}

// MARK: - Model picker

struct ModelPickerOverlay: View {
    @EnvironmentObject private var model: AppModel
    @State private var query = ""

    var body: some View {
        PalettePanel(
            placeholder: "Switch model…",
            prefixSymbol: "cpu",
            query: $query,
            items: items,
            emptyMessage: "No model matches “\(query)”.",
            footer: [("use", ["↩"]), ("move", ["↑", "↓"]), ("close", ["esc"])],
            onDismiss: model.dismissOverlay
        )
    }

    private var items: [PaletteItem] {
        let current = model.selectedDigest?.modelID
        var chat = ModelCatalog.partition(model.catalog).chat
        if chat.isEmpty {
            chat = ModelCatalog.fallbackChat.map { ModelInfo(id: $0, kind: .chat) }
        }
        if let current, !chat.contains(where: { $0.id == current }) {
            chat.insert(ModelInfo(id: current, kind: .chat), at: 0)
        }
        let trimmed = query.trimmingCharacters(in: .whitespaces)
        let filtered: [(ModelInfo, [Int])] = chat.compactMap { info in
            guard !trimmed.isEmpty else { return (info, []) }
            guard let hit = FuzzyMatch.score(query: trimmed, candidate: info.id) else { return nil }
            return (info, hit.matched)
        }
        return filtered.map { info, matches in
            let allowed = EffortRules.allowed(for: info.id)
            return PaletteItem(
                id: info.id,
                title: info.id,
                titleMatches: matches,
                subtitle: allowed.isEmpty
                    ? "No reasoning effort control"
                    : "Effort: " + allowed.map(\.label).joined(separator: " · "),
                symbol: info.id == current ? "checkmark.circle.fill" : "cpu",
                run: { model.setModel(info.id) }
            )
        }
    }
}

// MARK: - Rename

struct RenameOverlay: View {
    @EnvironmentObject private var model: AppModel
    @State private var title = ""
    @FocusState private var editing: Bool

    var body: some View {
        OverlayPanel(width: 460, onDismiss: model.dismissOverlay) {
            VStack(alignment: .leading, spacing: 10) {
                SectionLabel(text: "Rename chat")
                TextField("New chat", text: $title)
                    .textFieldStyle(.plain)
                    .font(.system(size: 17, weight: .medium))
                    .focused($editing)
                    .onSubmit(commit)
                    .onKeyPress(.escape) {
                        model.dismissOverlay()
                        return .handled
                    }
                Hairline()
                HStack(spacing: 14) {
                    HStack(spacing: 4) {
                        Keycap(glyph: "↩")
                        Text("save").font(Theme.labelSmall).foregroundStyle(Theme.inkTertiary)
                    }
                    HStack(spacing: 4) {
                        Keycap(glyph: "esc")
                        Text("cancel").font(Theme.labelSmall).foregroundStyle(Theme.inkTertiary)
                    }
                    Spacer()
                }
            }
            .padding(16)
        }
        .onAppear {
            title = model.selectedDigest?.title ?? ""
            editing = true
        }
    }

    private func commit() {
        model.renameSelected(to: title)
        model.dismissOverlay()
    }
}

// MARK: - Cheat sheet

struct ShortcutsOverlay: View {
    @EnvironmentObject private var model: AppModel

    var body: some View {
        OverlayPanel(width: 720, onDismiss: model.dismissOverlay) {
            header
            Hairline()
            ScrollView {
                LazyVGrid(
                    columns: [GridItem(.flexible(), spacing: 26), GridItem(.flexible(), spacing: 26)],
                    alignment: .leading,
                    spacing: 22
                ) {
                    ForEach(groups, id: \.title) { group in
                        VStack(alignment: .leading, spacing: 6) {
                            SectionLabel(text: group.title)
                                .padding(.bottom, 2)
                            ForEach(group.rows) { row in
                                HStack(spacing: 8) {
                                    Text(row.label)
                                        .font(Theme.label)
                                        .foregroundStyle(Theme.inkSecondary)
                                        .lineLimit(1)
                                    Spacer(minLength: 8)
                                    ShortcutHint(shortcut: row.shortcut)
                                }
                            }
                        }
                    }
                }
                .padding(18)
            }
            .frame(maxHeight: 440)
        }
    }

    private var header: some View {
        HStack(spacing: 10) {
            Image(systemName: "keyboard")
                .foregroundStyle(Theme.iris)
            Text("Keyboard shortcuts")
                .font(Theme.display(15))
                .foregroundStyle(Theme.ink)
            Spacer()
            Text("Every action in this app has a key")
                .font(Theme.labelSmall)
                .foregroundStyle(Theme.inkTertiary)
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 13)
    }

    private struct Row: Identifiable {
        var id: String
        var label: String
        var shortcut: Shortcut
    }

    private struct Group {
        var title: String
        var rows: [Row]
    }

    private var groups: [Group] {
        var result: [Group] = CommandSection.allCases.compactMap { section in
            let rows = model.commands
                .filter { $0.section == section && !$0.id.hasPrefix("go.chat.") }
                .compactMap { command -> Row? in
                    guard let shortcut = command.shortcut else { return nil }
                    return Row(id: command.id, label: command.title, shortcut: shortcut)
                }
            guard !rows.isEmpty else { return nil }
            return Group(title: section.title, rows: rows)
        }
        result.append(
            Group(
                title: "Browsing messages (⎋ from the composer)",
                rows: TranscriptKeyMap.all.map {
                    Row(id: $0.id, label: $0.label, shortcut: $0.shortcut)
                }
            )
        )
        result.append(
            Group(
                title: "Composer",
                rows: [
                    Row(id: "send", label: "Send", shortcut: Shortcut(.ret, [])),
                    Row(id: "newline", label: "New line", shortcut: Shortcut(.ret, .shift)),
                    Row(id: "sendAlt", label: "Send", shortcut: Shortcut(.ret, .command)),
                    Row(id: "browse", label: "Browse messages", shortcut: Shortcut(.escape, [])),
                    Row(id: "jump", label: "Go to chat 1–9", shortcut: Shortcut(.digit(1))),
                ]
            )
        )
        return result
    }
}
