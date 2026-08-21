import SwiftUI

/// A modifier set that is `Hashable`/`Sendable` and maps onto both SwiftUI's
/// `EventModifiers` (for menu shortcuts) and `onKeyPress` matching.
struct KeyMods: OptionSet, Hashable, Sendable {
    let rawValue: Int

    static let command = KeyMods(rawValue: 1 << 0)
    static let shift = KeyMods(rawValue: 1 << 1)
    static let option = KeyMods(rawValue: 1 << 2)
    static let control = KeyMods(rawValue: 1 << 3)

    var eventModifiers: EventModifiers {
        var result: EventModifiers = []
        if contains(.command) { result.insert(.command) }
        if contains(.shift) { result.insert(.shift) }
        if contains(.option) { result.insert(.option) }
        if contains(.control) { result.insert(.control) }
        return result
    }

    /// Glyphs in the order macOS renders them in menus.
    var glyphs: [String] {
        var result: [String] = []
        if contains(.control) { result.append("⌃") }
        if contains(.option) { result.append("⌥") }
        if contains(.shift) { result.append("⇧") }
        if contains(.command) { result.append("⌘") }
        return result
    }
}

/// A key, separated from its modifiers so it can be drawn as a glyph and
/// converted to a `KeyEquivalent` without stringly-typed guesswork.
enum KeyToken: Hashable, Sendable {
    case character(Character)
    case digit(Int)
    case ret
    case escape
    case delete
    case tab
    case space
    case up
    case down
    case left
    case right
    case slash

    var glyph: String {
        switch self {
        case .character(let value): String(value).uppercased()
        case .digit(let value): String(value)
        case .ret: "↩"
        case .escape: "esc"
        case .delete: "⌫"
        case .tab: "⇥"
        case .space: "␣"
        case .up: "↑"
        case .down: "↓"
        case .left: "←"
        case .right: "→"
        case .slash: "/"
        }
    }

    var keyEquivalent: KeyEquivalent {
        switch self {
        case .character(let value): KeyEquivalent(value)
        case .digit(let value): KeyEquivalent(Character("\(value)"))
        case .ret: .return
        case .escape: .escape
        case .delete: .delete
        case .tab: .tab
        case .space: .space
        case .up: .upArrow
        case .down: .downArrow
        case .left: .leftArrow
        case .right: .rightArrow
        case .slash: KeyEquivalent("/")
        }
    }
}

struct Shortcut: Hashable, Sendable {
    var key: KeyToken
    var mods: KeyMods

    init(_ key: KeyToken, _ mods: KeyMods = .command) {
        self.key = key
        self.mods = mods
    }

    /// A bare key with no modifiers — only valid inside transcript focus mode,
    /// where single letters are navigation rather than typing.
    static func bare(_ character: Character) -> Shortcut {
        Shortcut(.character(character), [])
    }

    var glyphs: [String] { mods.glyphs + [key.glyph] }

    var keyboardShortcut: KeyboardShortcut {
        KeyboardShortcut(key.keyEquivalent, modifiers: mods.eventModifiers)
    }

    /// Stable text form, used by the palette's search index and by tests.
    var display: String { glyphs.joined() }
}

// MARK: - Rendering

/// The app's signature element: every affordance carries its own key.
struct Keycap: View {
    var glyph: String
    var emphasized: Bool = false

    var body: some View {
        Text(glyph)
            .font(Theme.monoSmall)
            .foregroundStyle(emphasized ? Theme.ink : Theme.inkSecondary)
            .frame(minWidth: 17)
            .padding(.horizontal, 4)
            .padding(.vertical, 2)
            .background {
                RoundedRectangle(cornerRadius: 4, style: .continuous)
                    .fill(emphasized ? Theme.tint(Theme.iris, 0.16) : Theme.hairline)
                    .overlay {
                        RoundedRectangle(cornerRadius: 4, style: .continuous)
                            .strokeBorder(emphasized ? Theme.tint(Theme.iris, 0.35) : Theme.hairline, lineWidth: 1)
                    }
            }
            .fixedSize()
    }
}

struct ShortcutHint: View {
    var shortcut: Shortcut
    var emphasized: Bool = false

    var body: some View {
        HStack(spacing: 2) {
            ForEach(Array(shortcut.glyphs.enumerated()), id: \.offset) { _, glyph in
                Keycap(glyph: glyph, emphasized: emphasized)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(shortcut.display)
    }
}
