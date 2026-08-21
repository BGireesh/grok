import SwiftUI

/// One row in any keyboard picker — the palette, the chat switcher, the model
/// list. Keeping them a single shape means one list widget and one key map.
struct PaletteItem: Identifiable {
    enum Trailing {
        case none
        case shortcut(Shortcut)
        case chips([String])
    }

    var id: String
    var title: String
    var titleMatches: [Int] = []
    var subtitle: String?
    var symbol: String
    var trailing: Trailing = .none
    var section: String?
    var isEnabled: Bool = true
    var run: @MainActor () -> Void
}

/// A search field over a keyboard-driven list. ↑↓ or ⌃p/⌃n move, ↩ runs,
/// ⎋ closes — the same contract in every overlay.
struct PalettePanel: View {
    var placeholder: String
    var prefixSymbol: String
    @Binding var query: String
    var items: [PaletteItem]
    var emptyMessage: String
    var footer: [(label: String, glyphs: [String])]
    var onDismiss: () -> Void

    @State private var cursor = 0
    @FocusState private var searching: Bool

    private var enabledIndices: [Int] {
        items.indices.filter { items[$0].isEnabled }
    }

    var body: some View {
        OverlayPanel(onDismiss: onDismiss) {
            searchRow
            Hairline()
            list
            Hairline()
            footerRow
        }
        .onAppear {
            searching = true
            cursor = enabledIndices.first ?? 0
        }
        .onChange(of: items.map(\.id)) { _, _ in
            if items[safe: cursor]?.isEnabled != true {
                cursor = enabledIndices.first ?? 0
            }
        }
    }

    private var searchRow: some View {
        HStack(spacing: 10) {
            Image(systemName: prefixSymbol)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)
            TextField(placeholder, text: $query)
                .textFieldStyle(.plain)
                .font(.system(size: 16, weight: .regular))
                .focused($searching)
                .onKeyPress(.downArrow) { move(1) }
                .onKeyPress(.upArrow) { move(-1) }
                .onKeyPress(.return) { choose() }
                .onKeyPress(.escape) {
                    onDismiss()
                    return .handled
                }
                .onKeyPress(keys: ["n", "p"]) { press in
                    guard press.modifiers.contains(.control) else { return .ignored }
                    return move(press.key == "n" ? 1 : -1)
                }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 13)
    }

    private var list: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0, pinnedViews: []) {
                    if items.isEmpty {
                        Text(emptyMessage)
                            .font(Theme.label)
                            .foregroundStyle(Theme.inkTertiary)
                            .padding(.horizontal, 16)
                            .padding(.vertical, 22)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                        if let section = item.section, section != items[safe: index - 1]?.section {
                            SectionLabel(text: section)
                                .padding(.horizontal, 16)
                                .padding(.top, index == 0 ? 8 : 14)
                                .padding(.bottom, 4)
                        }
                        row(item, selected: index == cursor)
                            .id(item.id)
                            .onTapGesture {
                                guard item.isEnabled else { return }
                                cursor = index
                                choose()
                            }
                    }
                }
                .padding(.vertical, 4)
            }
            .frame(maxHeight: 372)
            .onChange(of: cursor) { _, new in
                guard let id = items[safe: new]?.id else { return }
                withAnimation(.easeOut(duration: 0.12)) {
                    proxy.scrollTo(id, anchor: .center)
                }
            }
        }
    }

    private func row(_ item: PaletteItem, selected: Bool) -> some View {
        HStack(spacing: 10) {
            Image(systemName: item.symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(selected ? Theme.iris : Theme.inkTertiary)
                .frame(width: 18)
            VStack(alignment: .leading, spacing: 1) {
                Highlighted.text(item.title, matched: item.titleMatches, tint: Theme.iris)
                    .font(Theme.labelLarge)
                    .foregroundStyle(item.isEnabled ? Theme.ink : Theme.inkTertiary)
                    .lineLimit(1)
                if let subtitle = item.subtitle, !subtitle.isEmpty {
                    Text(subtitle)
                        .font(Theme.labelSmall)
                        .foregroundStyle(Theme.inkTertiary)
                        .lineLimit(1)
                }
            }
            Spacer(minLength: 8)
            trailing(item, selected: selected)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .background {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(selected ? Theme.tint(Theme.iris, 0.14) : .clear)
                .overlay(alignment: .leading) {
                    if selected {
                        RoundedRectangle(cornerRadius: 2, style: .continuous)
                            .fill(Theme.iris)
                            .frame(width: 2.5)
                            .padding(.vertical, 5)
                    }
                }
        }
        .padding(.horizontal, 8)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func trailing(_ item: PaletteItem, selected: Bool) -> some View {
        switch item.trailing {
        case .none:
            EmptyView()
        case .shortcut(let shortcut):
            ShortcutHint(shortcut: shortcut, emphasized: selected)
        case .chips(let values):
            HStack(spacing: 4) {
                ForEach(values, id: \.self) { value in
                    Text(value)
                        .font(Theme.monoSmall)
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
        }
    }

    private var footerRow: some View {
        HStack(spacing: 14) {
            ForEach(Array(footer.enumerated()), id: \.offset) { _, hint in
                HStack(spacing: 4) {
                    ForEach(hint.glyphs, id: \.self) { glyph in
                        Keycap(glyph: glyph)
                    }
                    Text(hint.label)
                        .font(Theme.labelSmall)
                        .foregroundStyle(Theme.inkTertiary)
                }
            }
            Spacer()
            Text("\(items.filter(\.isEnabled).count)")
                .font(Theme.monoSmall)
                .foregroundStyle(Theme.inkFaint)
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
    }

    // MARK: Keyboard

    private func move(_ delta: Int) -> KeyPress.Result {
        let candidates = enabledIndices
        guard !candidates.isEmpty else { return .handled }
        let position = candidates.firstIndex(of: cursor) ?? 0
        let next = (position + delta + candidates.count) % candidates.count
        cursor = candidates[next]
        return .handled
    }

    private func choose() -> KeyPress.Result {
        guard let item = items[safe: cursor], item.isEnabled else { return .handled }
        onDismiss()
        item.run()
        return .handled
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        indices.contains(index) ? self[index] : nil
    }
}
