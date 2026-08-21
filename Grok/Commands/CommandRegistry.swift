import Foundation

@MainActor
extension AppModel {
    /// The single source of truth for what this app can do.
    ///
    /// The menu bar, ⌘K palette, and ⌘/ cheat sheet all render from this list.
    var commands: [AppCommand] {
        let digest = selectedDigest
        // One fetch per build: `searchEnabled` and `effort` both live on the row.
        let row = selectedConversation()
        let conversation = digest
        let hasChat = digest != nil
        let streaming = chatSession.isStreaming
        let searchOn = row?.searchEnabled ?? false
        let effort = row?.effort

        var result: [AppCommand] = [
            AppCommand(
                id: "chat.new",
                title: "New chat",
                section: .chat,
                symbol: "plus.square",
                shortcut: Shortcut(.character("n")),
                run: { [weak self] in self?.newChat() }
            ),
            AppCommand(
                id: "chat.rename",
                title: "Rename chat…",
                subtitle: conversation?.title,
                section: .chat,
                symbol: "pencil",
                shortcut: Shortcut(.character("r")),
                isEnabled: hasChat,
                run: { [weak self] in self?.present(.rename) }
            ),
            AppCommand(
                id: "chat.delete",
                title: "Delete chat",
                subtitle: conversation?.title,
                section: .chat,
                symbol: "trash",
                shortcut: Shortcut(.delete),
                isEnabled: hasChat,
                run: { [weak self] in self?.deleteSelectedChat() }
            ),
            AppCommand(
                id: "chat.copyReply",
                title: "Copy last reply",
                section: .chat,
                symbol: "doc.on.doc",
                shortcut: Shortcut(.character("c"), [.command, .shift]),
                isEnabled: hasChat,
                run: { [weak self] in self?.copyLastReply() }
            ),
            AppCommand(
                id: "chat.copyTranscript",
                title: "Copy whole transcript",
                subtitle: "As Markdown",
                section: .chat,
                symbol: "doc.on.clipboard",
                shortcut: Shortcut(.character("t"), [.command, .shift]),
                isEnabled: hasChat,
                run: { [weak self] in self?.copyTranscript() }
            ),
            AppCommand(
                id: "chat.export",
                title: "Export as Markdown…",
                section: .chat,
                symbol: "square.and.arrow.down",
                shortcut: Shortcut(.character("e"), [.command, .shift]),
                isEnabled: hasChat,
                run: { [weak self] in self?.exportTranscript() }
            ),

            AppCommand(
                id: "session.model",
                title: "Change model…",
                subtitle: conversation?.modelID,
                section: .session,
                symbol: "cpu",
                shortcut: Shortcut(.character("m"), [.command, .option]),
                isEnabled: hasChat,
                run: { [weak self] in self?.present(.modelPicker) }
            ),
            AppCommand(
                id: "session.effort",
                title: "Cycle reasoning effort",
                subtitle: effort.map { "Now \($0.label)" } ?? "Not available on this model",
                section: .session,
                symbol: "gauge.with.dots.needle.67percent",
                shortcut: Shortcut(.character("e"), [.command, .option]),
                isEnabled: hasChat,
                run: { [weak self] in self?.cycleEffort() }
            ),
            AppCommand(
                id: "session.search",
                title: searchOn ? "Turn live search off" : "Turn live search on",
                section: .session,
                symbol: searchOn ? "globe.badge.chevron.backward" : "globe",
                shortcut: Shortcut(.character("s"), [.command, .shift]),
                isEnabled: hasChat,
                run: { [weak self] in self?.toggleLiveSearch() }
            ),
            AppCommand(
                id: "session.regenerate",
                title: "Regenerate reply",
                section: .session,
                symbol: "arrow.clockwise",
                shortcut: Shortcut(.character("r"), [.command, .shift]),
                isEnabled: hasChat && !streaming,
                run: { [weak self] in self?.regenerate() }
            ),
            AppCommand(
                id: "session.stop",
                title: "Stop streaming",
                section: .session,
                symbol: "stop.circle",
                shortcut: Shortcut(.character("."), [.command]),
                isEnabled: streaming,
                run: { [weak self] in self?.stopStreaming() }
            ),
            AppCommand(
                id: "session.attach",
                title: "Attach files…",
                section: .session,
                symbol: "paperclip",
                shortcut: Shortcut(.character("u")),
                isEnabled: hasChat && !streaming,
                run: { [weak self] in self?.signals.send(.attachFiles) }
            ),
            AppCommand(
                id: "session.clearAttachments",
                title: "Remove attachments",
                section: .session,
                symbol: "paperclip.badge.ellipsis",
                shortcut: Shortcut(.delete, [.command, .option]),
                isEnabled: hasChat,
                run: { [weak self] in self?.signals.send(.clearAttachments) }
            ),
            AppCommand(
                id: "session.aspectRatio",
                title: "Cycle image aspect ratio",
                subtitle: "Imagine mode",
                section: .session,
                symbol: "aspectratio",
                shortcut: Shortcut(.character("a"), [.command, .option]),
                isEnabled: hasChat,
                run: { [weak self] in self?.signals.send(.cycleAspectRatio) }
            ),
            AppCommand(
                id: "session.imageCount",
                title: "Cycle image count",
                subtitle: "Imagine mode",
                section: .session,
                symbol: "square.grid.2x2",
                shortcut: Shortcut(.character("n"), [.command, .option]),
                isEnabled: hasChat,
                run: { [weak self] in self?.signals.send(.cycleImageCount) }
            ),
            AppCommand(
                id: "session.imagine",
                title: "Toggle Imagine mode",
                subtitle: "Generate images instead of text",
                section: .session,
                symbol: "sparkles",
                shortcut: Shortcut(.character("i"), [.command, .shift]),
                isEnabled: hasChat && !streaming,
                run: { [weak self] in self?.signals.send(.toggleImagine) }
            ),

            AppCommand(
                id: "transcript.focus",
                title: "Focus composer",
                subtitle: "Type your next message",
                section: .transcript,
                symbol: "text.cursor",
                shortcut: Shortcut(.character("l")),
                run: { [weak self] in self?.focusComposer() }
            ),
            AppCommand(
                id: "transcript.browse",
                title: "Browse messages",
                subtitle: "Then j/k to move, c to copy",
                section: .transcript,
                symbol: "list.bullet.rectangle",
                shortcut: Shortcut(.character("j"), [.command]),
                isEnabled: hasChat,
                run: { [weak self] in self?.signals.send(.beginBrowsing) }
            ),
            AppCommand(
                id: "transcript.find",
                title: "Find in chat…",
                section: .transcript,
                symbol: "magnifyingglass",
                shortcut: Shortcut(.character("f")),
                isEnabled: hasChat,
                run: { [weak self] in self?.beginFind() }
            ),
            AppCommand(
                id: "transcript.findNext",
                title: "Next match",
                section: .transcript,
                symbol: "chevron.down",
                shortcut: Shortcut(.character("g")),
                isEnabled: findActive,
                run: { [weak self] in self?.signals.send(.findNext) }
            ),
            AppCommand(
                id: "transcript.findPrevious",
                title: "Previous match",
                section: .transcript,
                symbol: "chevron.up",
                shortcut: Shortcut(.character("g"), [.command, .shift]),
                isEnabled: findActive,
                run: { [weak self] in self?.signals.send(.findPrevious) }
            ),
            AppCommand(
                id: "transcript.latest",
                title: "Jump to latest",
                section: .transcript,
                symbol: "arrow.down.to.line",
                shortcut: Shortcut(.down, [.command, .shift]),
                isEnabled: hasChat,
                run: { [weak self] in self?.signals.send(.scrollToLatest) }
            ),

            AppCommand(
                id: "go.palette",
                title: "Command palette",
                subtitle: "Every action, searchable",
                section: .navigate,
                symbol: "command",
                shortcut: Shortcut(.character("k")),
                run: { [weak self] in self?.toggle(.commandPalette) }
            ),
            AppCommand(
                id: "go.switcher",
                title: "Go to chat…",
                section: .navigate,
                symbol: "arrow.left.arrow.right",
                shortcut: Shortcut(.character("p")),
                run: { [weak self] in self?.toggle(.quickSwitcher) }
            ),
            AppCommand(
                id: "go.next",
                title: "Next chat",
                section: .navigate,
                symbol: "chevron.down.square",
                shortcut: Shortcut(.down, [.command, .option]),
                isEnabled: digests.count > 1,
                run: { [weak self] in self?.stepSelection(by: 1) }
            ),
            AppCommand(
                id: "go.previous",
                title: "Previous chat",
                section: .navigate,
                symbol: "chevron.up.square",
                shortcut: Shortcut(.up, [.command, .option]),
                isEnabled: digests.count > 1,
                run: { [weak self] in self?.stepSelection(by: -1) }
            ),

            AppCommand(
                id: "view.sidebar",
                title: sidebarVisible ? "Hide sidebar" : "Show sidebar",
                section: .view,
                symbol: "sidebar.left",
                shortcut: Shortcut(.character("s"), [.command, .control]),
                run: { [weak self] in self?.toggleSidebar() }
            ),
            AppCommand(
                id: "view.appearance",
                title: "Cycle appearance",
                subtitle: "System, light, dark",
                section: .view,
                symbol: "circle.lefthalf.filled",
                shortcut: Shortcut(.character("d"), [.command, .shift]),
                run: { [weak self] in self?.cycleAppearance() }
            ),
            AppCommand(
                id: "view.shortcuts",
                title: "Keyboard shortcuts",
                section: .view,
                symbol: "keyboard",
                shortcut: Shortcut(.slash),
                run: { [weak self] in self?.toggle(.shortcuts) }
            ),

            AppCommand(
                id: "account.connectors",
                title: "Connectors…",
                subtitle: "\(connectors.statuses.filter(\.isConnected).count) connected",
                section: .account,
                symbol: "puzzlepiece.extension",
                shortcut: Shortcut(.character("l"), [.command, .shift]),
                run: { [weak self] in self?.showingMarketplace = true }
            ),
            AppCommand(
                id: "account.signOut",
                title: "Sign out",
                subtitle: auth.userEmail,
                section: .account,
                symbol: "rectangle.portrait.and.arrow.right",
                shortcut: nil,
                isEnabled: auth.isAuthenticated,
                run: { [weak self] in
                    guard let self else { return }
                    Task { await self.signOut() }
                }
            ),
        ]

        result.append(contentsOf: chatJumpCommands)
        return result
    }

    /// ⌘1…⌘9 jump straight to a chat, and the menu shows their real titles.
    var chatJumpCommands: [AppCommand] {
        digests.prefix(9).enumerated().map { index, digest in
            AppCommand(
                id: "go.chat.\(index)",
                title: digest.title,
                subtitle: digest.modelID,
                section: .navigate,
                symbol: "number",
                shortcut: Shortcut(.digit(index + 1)),
                run: { [weak self] in self?.selectChat(at: index) }
            )
        }
    }

    func command(id: String) -> AppCommand? {
        commands.first { $0.id == id }
    }

    func shortcut(for id: String) -> Shortcut? {
        command(id: id)?.shortcut
    }

    var liveSearchIsOn: Bool {
        selectedConversation()?.searchEnabled ?? false
    }

    var currentEffort: Effort? {
        selectedConversation()?.effort
    }
}
