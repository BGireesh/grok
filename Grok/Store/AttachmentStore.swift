import Foundation

struct AttachmentStore: Sendable {
    var root: URL

    static var applicationSupportRoot: URL {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("Grok/attachments", isDirectory: true)
    }

    init(root: URL = AttachmentStore.applicationSupportRoot) {
        self.root = root
    }

    func directory(for conversationID: UUID) -> URL {
        root.appendingPathComponent(conversationID.uuidString, isDirectory: true)
    }

    func copyIn(conversationID: UUID, id: UUID, from source: URL) throws -> (relativePath: String, byteSize: Int) {
        let destination = fileURL(conversationID: conversationID, id: id)
        try prepareDirectory(for: conversationID)
        let fm = FileManager.default
        if fm.fileExists(atPath: destination.path) {
            try fm.removeItem(at: destination)
        }
        try fm.copyItem(at: source, to: destination)
        let attrs = try fm.attributesOfItem(atPath: destination.path)
        let byteSize = (attrs[.size] as? NSNumber)?.intValue ?? 0
        return (relativePath(conversationID: conversationID, id: id), byteSize)
    }

    func write(conversationID: UUID, id: UUID, filename _: String, data: Data) throws -> String {
        let destination = fileURL(conversationID: conversationID, id: id)
        try prepareDirectory(for: conversationID)
        try data.write(to: destination, options: .atomic)
        return relativePath(conversationID: conversationID, id: id)
    }

    func deleteAll(conversationID: UUID) throws {
        let dir = directory(for: conversationID)
        let fm = FileManager.default
        if fm.fileExists(atPath: dir.path) {
            try fm.removeItem(at: dir)
        }
    }

    private func fileURL(conversationID: UUID, id: UUID) -> URL {
        directory(for: conversationID).appendingPathComponent(id.uuidString, isDirectory: false)
    }

    private func relativePath(conversationID: UUID, id: UUID) -> String {
        "\(conversationID.uuidString)/\(id.uuidString)"
    }

    private func prepareDirectory(for conversationID: UUID) throws {
        try FileManager.default.createDirectory(
            at: directory(for: conversationID),
            withIntermediateDirectories: true
        )
    }
}
