import SwiftUI

/// The toolbar for the open chat. Every control shows its key in the tooltip
/// and opens the same overlay the palette would.
struct SessionBar: View {
    @Bindable var conversation: Conversation
    @EnvironmentObject private var model: AppModel
    @EnvironmentObject private var chatSession: ChatSession

    private var allowedEffort: [Effort] {
        EffortRules.allowed(for: conversation.modelID)
    }

    var body: some View {
        HStack(spacing: 6) {
            if let chip = chatSession.activityChip {
                HStack(spacing: 5) {
                    StatusDot(color: Theme.iris, pulsing: true)
                    Text(chip)
                        .font(Theme.monoSmall)
                        .foregroundStyle(Theme.inkSecondary)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(Capsule().fill(Theme.hairline))
                .transition(.opacity)
            }

            Button {
                model.present(.modelPicker)
            } label: {
                Chip(text: conversation.modelID, symbol: "cpu", tone: Theme.inkSecondary)
            }
            .buttonStyle(.plain)
            .help("Change model  ⌥⌘M")

            if !allowedEffort.isEmpty {
                Button {
                    model.cycleEffort()
                } label: {
                    HStack(spacing: 5) {
                        EffortLadder(effort: conversation.effort)
                        Text(conversation.effort?.label ?? "—")
                            .font(Theme.monoLabel)
                            .foregroundStyle(Theme.inkSecondary)
                    }
                    .padding(.horizontal, 7)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.hairline))
                }
                .buttonStyle(.plain)
                .help("Cycle reasoning effort  ⌥⌘E")
            }

            KeyedIconButton(
                symbol: conversation.searchEnabled ? "globe" : "globe.badge.chevron.backward",
                help: conversation.searchEnabled ? "Live search is on" : "Live search is off",
                shortcut: Shortcut(.character("s"), [.command, .shift]),
                isOn: conversation.searchEnabled
            ) {
                model.toggleLiveSearch()
            }

            KeyedIconButton(
                symbol: "magnifyingglass",
                help: "Find in chat",
                shortcut: Shortcut(.character("f")),
                isOn: model.findActive
            ) {
                if model.findActive { model.endFind() } else { model.beginFind() }
            }

            KeyedIconButton(
                symbol: "command",
                help: "Command palette",
                shortcut: Shortcut(.character("k"))
            ) {
                model.toggle(.commandPalette)
            }
        }
        .onAppear { model.refreshCatalog() }
    }
}

/// Shown while find-in-chat is open. Counts matches and steps through them.
struct FindBar: View {
    @EnvironmentObject private var model: AppModel
    var matchCount: Int
    var cursor: Int
    var onNext: () -> Void
    var onPrevious: () -> Void

    @FocusState private var focused: Bool

    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: "magnifyingglass")
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(Theme.inkTertiary)

            TextField("Find in this chat", text: $model.findQuery)
                .textFieldStyle(.plain)
                .font(Theme.label)
                .focused($focused)
                .onKeyPress(.escape) {
                    model.endFind()
                    return .handled
                }
                .onKeyPress(.return) {
                    onNext()
                    return .handled
                }

            Text(matchCount == 0
                ? (model.findQuery.isEmpty ? "" : "no matches")
                : "\(min(cursor + 1, matchCount)) of \(matchCount)")
                .font(Theme.monoSmall)
                .foregroundStyle(Theme.inkTertiary)
                .frame(minWidth: 60, alignment: .trailing)

            KeyedIconButton(
                symbol: "chevron.up",
                help: "Previous match",
                shortcut: Shortcut(.character("g"), [.command, .shift]),
                action: onPrevious
            )
            .disabled(matchCount == 0)

            KeyedIconButton(
                symbol: "chevron.down",
                help: "Next match",
                shortcut: Shortcut(.character("g")),
                action: onNext
            )
            .disabled(matchCount == 0)

            KeyedIconButton(symbol: "xmark", help: "Close find", shortcut: Shortcut(.escape, [])) {
                model.endFind()
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .background(.bar)
        .overlay(alignment: .bottom) { Hairline() }
        .onAppear { focused = true }
    }
}
