import Foundation
import SwiftData
import Testing
@testable import Grok

@MainActor
struct ConversationStoreTests {
    @Test func createAppendRenameAndDeleteCascadesMessagesAndFiles() throws {
        let harness = try Harness()
        defer { harness.cleanup() }

        let conversation = try harness.store.create(
            modelID: "grok-4.6",
            effort: .high,
            searchEnabled: true
        )
        #expect(conversation.title == "New chat")
        #expect(conversation.modelID == "grok-4.6")
        #expect(conversation.effortRaw == Effort.high.rawValue)
        #expect(conversation.effort == .high)
        #expect(conversation.searchEnabled)
        #expect(try harness.store.allNewestFirst().map(\.id) == [conversation.id])

        let user = try harness.store.appendMessage(
            to: conversation,
            role: .user,
            text: "Hello there",
            status: .complete
        )
        let assistant = try harness.store.appendMessage(
            to: conversation,
            role: .assistant,
            text: "Hi",
            status: .complete
        )
        #expect(user.role == .user)
        #expect(user.status == .complete)
        #expect(user.text == "Hello there")
        #expect(assistant.role == .assistant)
        #expect(conversation.messages.count == 2)

        let row = Grok.Attachment(
            filename: "clip.txt",
            uti: "public.plain-text",
            byteSize: 4,
            relativePath: "\(conversation.id.uuidString)/pending",
            kindRaw: AttachmentKind.text.rawValue
        )
        user.attachments.append(row)
        let generated = Grok.Attachment(
            filename: "out.png",
            uti: "public.png",
            byteSize: 1,
            relativePath: "\(conversation.id.uuidString)/out",
            kindRaw: AttachmentKind.image.rawValue
        )
        assistant.generatedImages.append(generated)
        try harness.container.mainContext.save()
        #expect(try harness.container.mainContext.fetch(FetchDescriptor<Message>()).count == 2)
        #expect(try harness.container.mainContext.fetch(FetchDescriptor<Grok.Attachment>()).count == 2)

        let attachmentID = UUID()
        _ = try harness.files.write(
            conversationID: conversation.id,
            id: attachmentID,
            filename: "clip.txt",
            data: Data("file".utf8)
        )
        #expect(FileManager.default.fileExists(atPath: harness.files.directory(for: conversation.id).path))

        try harness.store.rename(conversation, title: "Renamed chat")
        #expect(conversation.title == "Renamed chat")

        let conversationID = conversation.id
        try harness.store.delete(conversation, files: harness.files)

        #expect(try harness.store.allNewestFirst().isEmpty)
        #expect(try harness.container.mainContext.fetch(FetchDescriptor<Message>()).isEmpty)
        #expect(try harness.container.mainContext.fetch(FetchDescriptor<Grok.Attachment>()).isEmpty)
        #expect(!FileManager.default.fileExists(
            atPath: harness.tempRoot.appendingPathComponent(conversationID.uuidString).path
        ))
    }

    @Test func allNewestFirstOrdersByUpdatedAt() throws {
        let harness = try Harness()
        defer { harness.cleanup() }

        let first = try harness.store.create(modelID: "grok-4.6", effort: nil, searchEnabled: false)
        let second = try harness.store.create(modelID: "grok-4.5", effort: Effort.none, searchEnabled: false)
        #expect(second.effortRaw == Effort.none.rawValue)
        #expect(second.effort == Effort.none)
        #expect(first.effortRaw == nil)

        first.updatedAt = Date(timeIntervalSince1970: 100)
        second.updatedAt = Date(timeIntervalSince1970: 200)
        try harness.container.mainContext.save()

        #expect(try harness.store.allNewestFirst().map(\.id) == [second.id, first.id])

        try harness.store.rename(first, title: "Bumped")
        #expect(try harness.store.allNewestFirst().map(\.id) == [first.id, second.id])
    }

    @Test func createWithNilEffortOmitsRawValue() throws {
        let harness = try Harness()
        defer { harness.cleanup() }

        let conversation = try harness.store.create(
            modelID: "grok-4.3",
            effort: nil,
            searchEnabled: false
        )
        #expect(conversation.effort == nil)
        #expect(conversation.effortRaw == nil)
        #expect(conversation.searchEnabled == false)
    }

    @Test func createReadsNewChatDefaultsFromUserDefaults() throws {
        let harness = try Harness()
        defer { harness.cleanup() }
        let suite = "Grok.NewChatDefaults.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defaults.removePersistentDomain(forName: suite)
        defer { defaults.removePersistentDomain(forName: suite) }

        let fallback = try harness.store.create(defaults: defaults)
        #expect(fallback.modelID == "grok-4.6")
        #expect(fallback.effort == .high)
        #expect(fallback.searchEnabled == false)

        defaults.set("grok-4.3", forKey: "defaultModelID")
        defaults.set("none", forKey: "defaultEffort")
        defaults.set(true, forKey: "defaultSearchEnabled")
        let custom = try harness.store.create(defaults: defaults)
        #expect(custom.modelID == "grok-4.3")
        #expect(custom.effort == Effort.none)
        #expect(custom.effortRaw == "none")
        #expect(custom.searchEnabled == true)

        defaults.set("grok-build-0.1", forKey: "defaultModelID")
        defaults.set("high", forKey: "defaultEffort")
        let omitted = try harness.store.create(defaults: defaults)
        #expect(omitted.modelID == "grok-build-0.1")
        #expect(omitted.effort == nil)
        #expect(omitted.effortRaw == nil)
    }
}

@MainActor
private struct Harness {
    let container: ModelContainer
    let store: ConversationStore
    let files: AttachmentStore
    let tempRoot: URL

    init() throws {
        let schema = Schema([Conversation.self, Message.self, Grok.Attachment.self])
        let configuration = ModelConfiguration(
            UUID().uuidString,
            schema: schema,
            isStoredInMemoryOnly: true,
            cloudKitDatabase: .none
        )
        container = try ModelContainer(for: schema, configurations: configuration)
        store = ConversationStore(container: container)
        tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("GrokConversationStoreTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)
        files = AttachmentStore(root: tempRoot)
    }

    func cleanup() {
        try? FileManager.default.removeItem(at: tempRoot)
    }
}
