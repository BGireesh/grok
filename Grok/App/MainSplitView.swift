import SwiftData
import SwiftUI

struct MainSplitView: View {
    @EnvironmentObject private var model: AppModel
    @Query(sort: \Conversation.updatedAt, order: .reverse) private var conversations: [Conversation]

    var body: some View {
        NavigationSplitView {
            SidebarView(conversations: conversations)
                .navigationSplitViewColumnWidth(min: 220, ideal: 260, max: 320)
        } detail: {
            if let conversation = selectedConversation {
                ChatThreadView(conversation: conversation)
                    .id(conversation.id)
            } else {
                ContentUnavailableView {
                    Text("Ask Grok")
                        .font(.largeTitle.weight(.semibold))
                }
            }
        }
        .frame(minWidth: 960, minHeight: 640)
        .safeAreaInset(edge: .top, spacing: 0) {
            AppErrorBanner()
        }
        .sheet(isPresented: $model.showingMarketplace) {
            MarketplaceView()
                .environmentObject(model.connectors)
        }
        .onAppear(perform: ensureSelection)
        .onChange(of: conversations.map(\.id)) { _, _ in
            ensureSelection()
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
