import SwiftUI

struct ConversationToolbar: View {
    @Bindable var conversation: Conversation
    @EnvironmentObject private var model: AppModel

    var body: some View {
        HStack(spacing: 8) {
            Picker("Model", selection: modelBinding) {
                ForEach(chatModels, id: \.id) { info in
                    Text(info.id).tag(info.id)
                }
            }
            .pickerStyle(.menu)
            .frame(minWidth: 128)
            .labelsHidden()
            .accessibilityLabel("Model")

            if !allowedEffort.isEmpty {
                Picker("Effort", selection: effortBinding) {
                    ForEach(allowedEffort, id: \.self) { effort in
                        Text(Self.label(for: effort)).tag(Optional.some(effort))
                    }
                }
                .pickerStyle(.menu)
                .frame(minWidth: 88)
                .labelsHidden()
                .accessibilityLabel("Effort")
            }

            Toggle("Live search", isOn: searchBinding)
        }
        .onAppear {
            model.refreshCatalog()
        }
    }

    private var chatModels: [ModelInfo] {
        var chat = ModelCatalog.partition(model.catalog).chat
        if chat.isEmpty {
            chat = ModelCatalog.fallbackChat.map { ModelInfo(id: $0, kind: .chat) }
        }
        if !chat.contains(where: { $0.id == conversation.modelID }) {
            chat.insert(ModelInfo(id: conversation.modelID, kind: .chat), at: 0)
        }
        return chat
    }

    private var allowedEffort: [Effort] {
        EffortRules.allowed(for: conversation.modelID)
    }

    private var modelBinding: Binding<String> {
        Binding(
            get: { conversation.modelID },
            set: { newID in
                conversation.modelID = newID
                reconcileEffort(for: newID)
                persist()
            }
        )
    }

    private var effortBinding: Binding<Effort?> {
        Binding(
            get: { conversation.effort },
            set: { newValue in
                conversation.effort = newValue
                persist()
            }
        )
    }

    private var searchBinding: Binding<Bool> {
        Binding(
            get: { conversation.searchEnabled },
            set: { newValue in
                conversation.searchEnabled = newValue
                persist()
            }
        )
    }

    private func reconcileEffort(for modelID: String) {
        let allowed = EffortRules.allowed(for: modelID)
        if allowed.isEmpty {
            conversation.effort = nil
        } else if let current = conversation.effort, allowed.contains(current) {
            return
        } else {
            conversation.effort = EffortRules.default(for: modelID)
        }
    }

    private func persist() {
        try? model.store.save()
    }

    private static func label(for effort: Effort) -> String {
        switch effort {
        case .none: "None"
        case .low: "Low"
        case .medium: "Medium"
        case .high: "High"
        case .xhigh: "xHigh"
        }
    }
}
