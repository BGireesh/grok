import SwiftData
import SwiftUI

struct MainSplitView: View {
    @EnvironmentObject private var model: AppModel
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]
    @State private var columns: NavigationSplitViewVisibility = .all

    var body: some View {
        NavigationSplitView(columnVisibility: $columns) {
            SidebarView(conversations: conversations)
                .navigationSplitViewColumnWidth(min: 232, ideal: 268, max: 340)
        } detail: {
            detail
        }
        .frame(minWidth: 900, minHeight: 620)
        .safeAreaInset(edge: .top, spacing: 0) {
            AppErrorBanner()
        }
        .overlay { OverlayHost() }
        .overlay { ToastLayer(toast: model.toast) }
        .sheet(isPresented: $model.showingMarketplace) {
            MarketplaceView()
                .environmentObject(model.connectors)
                .environmentObject(model)
        }
        .onAppear {
            model.syncDigests(conversations)
            ensureSelection()
        }
        .onChange(of: conversations.map(\.id)) { _, _ in
            model.syncDigests(conversations)
            ensureSelection()
        }
        .onChange(of: conversations.map { "\($0.title)\u{1F}\($0.modelID)\u{1F}\($0.updatedAt.timeIntervalSince1970)" }) { _, _ in
            model.syncDigests(conversations)
        }
        .onChange(of: model.sidebarVisible) { _, visible in
            withAnimation(.easeOut(duration: 0.18)) {
                columns = visible ? .all : .detailOnly
            }
        }
        .onChange(of: columns) { _, value in
            model.sidebarVisible = value != .detailOnly
        }
    }

    @ViewBuilder
    private var detail: some View {
        if let conversation = selectedConversation {
            ChatThreadView(conversation: conversation)
                .id(conversation.id)
        } else {
            VStack(spacing: 14) {
                Text("No chat open")
                    .font(Theme.display(22))
                    .foregroundStyle(Theme.inkSecondary)
                Button(action: model.newChat) {
                    HStack(spacing: 7) {
                        Text("New chat").font(Theme.labelLarge)
                        ShortcutHint(shortcut: Shortcut(.character("n")))
                    }
                }
                .buttonStyle(.plain)
                .foregroundStyle(Theme.ink)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var selectedConversation: Conversation? {
        if let id = model.selectedConversationID,
           let match = conversations.first(where: { $0.id == id })
        {
            return match
        }
        return conversations.first
    }

    private func ensureSelection() {
        if conversations.isEmpty {
            model.createChat()
            return
        }
        if let id = model.selectedConversationID,
           conversations.contains(where: { $0.id == id })
        {
            return
        }
        model.selectedConversationID = conversations.first?.id
    }
}
