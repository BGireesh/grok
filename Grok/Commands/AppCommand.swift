import Foundation

/// Where a command appears in the menu bar, the palette, and the cheat sheet.
enum CommandSection: String, CaseIterable, Identifiable, Sendable {
    case chat = "Chat"
    case session = "Session"
    case transcript = "Transcript"
    case navigate = "Go"
    case view = "View"
    case account = "Account"

    var id: String { rawValue }
    var title: String { rawValue }
}

/// One action, described once and reused everywhere.
///
/// The menu bar, the ⌘K palette, and the ⌘/ cheat sheet are all rendered from
/// this list, so a shortcut cannot drift out of sync with what it does.
struct AppCommand: Identifiable {
    var id: String
    var title: String
    var subtitle: String?
    var section: CommandSection
    var symbol: String
    var shortcut: Shortcut?
    var isEnabled: Bool = true
    var run: @MainActor () -> Void

    /// Bare-key shortcuts belong to transcript focus mode, never the menu bar —
    /// a menu item bound to plain "c" would swallow typing.
    var belongsInMenuBar: Bool {
        guard let shortcut else { return true }
        return !shortcut.mods.isEmpty
    }

    var searchText: String {
        [title, subtitle ?? "", section.title].joined(separator: " ")
    }
}

/// Single-letter bindings that are live only while the transcript holds focus.
enum TranscriptAction: String, CaseIterable, Sendable {
    case next
    case previous
    case top
    case bottom
    case copyMessage
    case copyCode
    case toggleReasoning
    case openCitation
    case openAttachment
    case saveAttachment
    case regenerate
    case editAndResend
    case returnToComposer

    var label: String {
        switch self {
        case .next: "Next message"
        case .previous: "Previous message"
        case .top: "First message"
        case .bottom: "Latest message"
        case .copyMessage: "Copy message"
        case .copyCode: "Copy code blocks"
        case .toggleReasoning: "Show or hide reasoning"
        case .openCitation: "Open first citation"
        case .openAttachment: "View first image"
        case .saveAttachment: "Save first image…"
        case .regenerate: "Regenerate reply"
        case .editAndResend: "Edit in composer"
        case .returnToComposer: "Back to composer"
        }
    }
}

struct TranscriptBinding: Identifiable {
    var action: TranscriptAction
    var shortcut: Shortcut
    var id: String { action.rawValue }
    var label: String { action.label }
}

/// Focus mode: press ⎋ in the composer and the transcript takes the keyboard,
/// so single letters become navigation instead of text.
enum TranscriptKeyMap {
    static let all: [TranscriptBinding] = [
        TranscriptBinding(action: .next, shortcut: .bare("j")),
        TranscriptBinding(action: .previous, shortcut: .bare("k")),
        TranscriptBinding(action: .top, shortcut: Shortcut(.character("g"), [])),
        TranscriptBinding(action: .bottom, shortcut: Shortcut(.character("g"), .shift)),
        TranscriptBinding(action: .copyMessage, shortcut: .bare("c")),
        TranscriptBinding(action: .copyCode, shortcut: .bare("y")),
        TranscriptBinding(action: .toggleReasoning, shortcut: .bare("t")),
        TranscriptBinding(action: .openCitation, shortcut: .bare("o")),
        TranscriptBinding(action: .openAttachment, shortcut: .bare("v")),
        TranscriptBinding(action: .saveAttachment, shortcut: .bare("s")),
        TranscriptBinding(action: .regenerate, shortcut: .bare("r")),
        TranscriptBinding(action: .editAndResend, shortcut: .bare("e")),
        TranscriptBinding(action: .returnToComposer, shortcut: Shortcut(.ret, [])),
    ]

    /// Arrow keys mirror j/k so the mode is usable without learning Vim.
    static let mirrored: [TranscriptAction: [Shortcut]] = [
        .next: [Shortcut(.down, [])],
        .previous: [Shortcut(.up, [])],
    ]

    static func action(for key: KeyToken, mods: KeyMods) -> TranscriptAction? {
        if let match = all.first(where: { $0.shortcut.key == key && $0.shortcut.mods == mods }) {
            return match.action
        }
        for (action, shortcuts) in mirrored {
            if shortcuts.contains(where: { $0.key == key && $0.mods == mods }) {
                return action
            }
        }
        return nil
    }
}
