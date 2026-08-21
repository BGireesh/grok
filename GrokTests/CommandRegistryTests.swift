import Foundation
import Testing
@testable import Grok

struct CommandRegistryTests {
    @MainActor
    @Test func everyMenuShortcutIsUnique() {
        let model = makeRegistryModel()
        var seen: [Shortcut: String] = [:]
        for command in model.commands where command.belongsInMenuBar {
            guard let shortcut = command.shortcut else { continue }
            if let existing = seen[shortcut] {
                Issue.record("\(shortcut.display) is bound to both \(existing) and \(command.id)")
            }
            seen[shortcut] = command.id
        }
        #expect(!seen.isEmpty)
    }

    @MainActor
    @Test func commandIDsAreUnique() {
        let model = makeRegistryModel()
        let ids = model.commands.map(\.id)
        #expect(Set(ids).count == ids.count)
    }

    @MainActor
    @Test func noCommandUsesAReservedSystemShortcut() {
        // ⌘Q, ⌘W, ⌘H, ⌘M and ⌘, belong to macOS; rebinding them breaks muscle memory.
        let reserved: Set<Shortcut> = [
            Shortcut(.character("q")),
            Shortcut(.character("w")),
            Shortcut(.character("h")),
            Shortcut(.character("m")),
            Shortcut(.character(",")),
        ]
        let model = makeRegistryModel()
        for command in model.commands {
            guard let shortcut = command.shortcut else { continue }
            #expect(!reserved.contains(shortcut), "\(command.id) claims \(shortcut.display)")
        }
    }

    @MainActor
    @Test func bareKeysNeverReachTheMenuBar() {
        let model = makeRegistryModel()
        for command in model.commands where command.belongsInMenuBar {
            if let shortcut = command.shortcut {
                #expect(!shortcut.mods.isEmpty, "\(command.id) would swallow plain typing")
            }
        }
    }

    @MainActor
    @Test func everySectionHasAtLeastOneCommand() {
        let model = makeRegistryModel()
        for section in CommandSection.allCases {
            #expect(model.commands.contains { $0.section == section }, "\(section.title) is empty")
        }
    }

    @MainActor
    @Test func chatJumpsAreCappedAtNine() {
        let model = makeRegistryModel()
        model.digests = (1...12).map { index in
            ConversationDigest(
                id: UUID(),
                title: "Chat \(index)",
                updatedAt: Date(),
                modelID: "grok-4.6",
                messageCount: 0,
                preview: ""
            )
        }
        #expect(model.chatJumpCommands.count == 9)
        #expect(model.chatJumpCommands.first?.shortcut == Shortcut(.digit(1)))
        #expect(model.chatJumpCommands.last?.shortcut == Shortcut(.digit(9)))
    }

    @MainActor
    @Test func commandsNeedingAChatAreDisabledWithNone() {
        let model = makeRegistryModel()
        model.digests = []
        let ids = ["chat.rename", "chat.delete", "chat.export", "session.model"]
        for id in ids {
            #expect(model.command(id: id)?.isEnabled == false, "\(id) should need an open chat")
        }
    }

    @MainActor
    @Test func stopIsOnlyEnabledWhileStreaming() {
        let model = makeRegistryModel()
        #expect(model.command(id: "session.stop")?.isEnabled == false)
    }

    @MainActor
    @Test func lookupByIDMatchesShortcutLookup() {
        let model = makeRegistryModel()
        #expect(model.shortcut(for: "go.palette") == Shortcut(.character("k")))
        #expect(model.shortcut(for: "nope.missing") == nil)
    }
}

struct TranscriptKeyMapTests {
    @Test func bindingsAreUnique() {
        var seen: Set<Shortcut> = []
        for binding in TranscriptKeyMap.all {
            #expect(seen.insert(binding.shortcut).inserted, "\(binding.shortcut.display) is bound twice")
        }
    }

    @Test func everyActionHasABinding() {
        let bound = Set(TranscriptKeyMap.all.map(\.action))
        for action in TranscriptAction.allCases {
            #expect(bound.contains(action), "\(action.rawValue) has no key")
        }
    }

    @Test func lowercaseKeysResolve() {
        #expect(TranscriptKeyMap.action(for: .character("j"), mods: []) == .next)
        #expect(TranscriptKeyMap.action(for: .character("c"), mods: []) == .copyMessage)
    }

    @Test func shiftGGoesToTheEnd() {
        #expect(TranscriptKeyMap.action(for: .character("g"), mods: .shift) == .bottom)
        #expect(TranscriptKeyMap.action(for: .character("g"), mods: []) == .top)
    }

    @Test func arrowKeysMirrorJAndK() {
        #expect(TranscriptKeyMap.action(for: .down, mods: []) == .next)
        #expect(TranscriptKeyMap.action(for: .up, mods: []) == .previous)
    }

    @Test func unboundKeyResolvesToNothing() {
        #expect(TranscriptKeyMap.action(for: .character("z"), mods: []) == nil)
    }

    @Test func modifiedKeyDoesNotMatchBareBinding() {
        #expect(TranscriptKeyMap.action(for: .character("j"), mods: .command) == nil)
    }
}

struct ShortcutRenderingTests {
    @Test func modifierGlyphsFollowMenuOrder() {
        let shortcut = Shortcut(.character("k"), [.command, .shift, .option, .control])
        #expect(shortcut.glyphs == ["⌃", "⌥", "⇧", "⌘", "K"])
    }

    @Test func displayJoinsGlyphs() {
        #expect(Shortcut(.character("n")).display == "⌘N")
    }

    @Test func specialKeysRenderAsGlyphs() {
        #expect(Shortcut(.ret, []).display == "↩")
        #expect(Shortcut(.delete).display == "⌘⌫")
        #expect(Shortcut(.escape, []).display == "esc")
        #expect(Shortcut(.slash).display == "⌘/")
    }

    @Test func bareHelperClearsModifiers() {
        #expect(Shortcut.bare("j").mods.isEmpty)
    }

    @Test func eventModifiersRoundTrip() {
        let mods: KeyMods = [.command, .option]
        #expect(mods.eventModifiers.contains(.command))
        #expect(mods.eventModifiers.contains(.option))
        #expect(!mods.eventModifiers.contains(.shift))
    }
}

@MainActor
private func makeRegistryModel() -> AppModel {
    let http = MockHTTP()
    let oauth = OAuthClient(http: http)
    let auth = AuthService(
        store: MemorySecretStore(),
        oauth: oauth,
        clock: FixedClock(date: Date(timeIntervalSince1970: 1_000_000)),
        modelsValidator: { _ in }
    )
    return AppModel(auth: auth, oauth: oauth, openURL: { _ in }, http: http)
}
