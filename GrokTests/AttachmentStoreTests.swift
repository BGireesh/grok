import Foundation
import Testing
@testable import Grok

struct AttachmentStoreTests {
    @Test func applicationSupportRootIsGrokAttachments() {
        let expected = FileManager.default
            .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Grok/attachments", isDirectory: true)
        #expect(AttachmentStore.applicationSupportRoot == expected)
    }

    @Test func writePutsBytesAtConversationAndAttachmentIDs() throws {
        try withTempStore { store, root in
            let conversationID = UUID()
            let attachmentID = UUID()
            let data = Data("hello-bytes".utf8)
            let relative = try store.write(
                conversationID: conversationID,
                id: attachmentID,
                filename: "notes.txt",
                data: data
            )

            let file = root
                .appendingPathComponent(conversationID.uuidString, isDirectory: true)
                .appendingPathComponent(attachmentID.uuidString)
            #expect(FileManager.default.fileExists(atPath: file.path))
            #expect(try Data(contentsOf: file) == data)
            #expect(relative == "\(conversationID.uuidString)/\(attachmentID.uuidString)")
            #expect(file.lastPathComponent == attachmentID.uuidString)
        }
    }

    @Test func copyInCopiesSourceAndReturnsSize() throws {
        try withTempStore { store, root in
            let conversationID = UUID()
            let attachmentID = UUID()
            let source = root.deletingLastPathComponent()
                .appendingPathComponent("source-\(UUID().uuidString).bin")
            let payload = Data("copied-bytes".utf8)
            try payload.write(to: source)
            defer { try? FileManager.default.removeItem(at: source) }

            let result = try store.copyIn(
                conversationID: conversationID,
                id: attachmentID,
                from: source
            )

            let file = store.directory(for: conversationID)
                .appendingPathComponent(attachmentID.uuidString)
            #expect(FileManager.default.fileExists(atPath: file.path))
            #expect(try Data(contentsOf: file) == payload)
            #expect(result.byteSize == payload.count)
            #expect(result.relativePath == "\(conversationID.uuidString)/\(attachmentID.uuidString)")
        }
    }

    @Test func deleteAllRemovesConversationDirectory() throws {
        try withTempStore { store, root in
            let conversationID = UUID()
            _ = try store.write(
                conversationID: conversationID,
                id: UUID(),
                filename: "a.png",
                data: Data([0x89, 0x50, 0x4E, 0x47])
            )
            let dir = store.directory(for: conversationID)
            #expect(FileManager.default.fileExists(atPath: dir.path))

            try store.deleteAll(conversationID: conversationID)
            #expect(!FileManager.default.fileExists(atPath: dir.path))
            #expect(!FileManager.default.fileExists(atPath: root.appendingPathComponent(conversationID.uuidString).path))
        }
    }

    @Test func deleteAllIsIdempotentWhenDirectoryIsMissing() throws {
        try withTempStore { store, _ in
            try store.deleteAll(conversationID: UUID())
        }
    }
}

private func withTempStore(_ body: (AttachmentStore, URL) throws -> Void) throws {
    let root = FileManager.default.temporaryDirectory
        .appendingPathComponent("GrokAttachmentTests-\(UUID().uuidString)", isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: root) }
    try body(AttachmentStore(root: root), root)
}
