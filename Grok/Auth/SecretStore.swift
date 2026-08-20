import Foundation

protocol SecretStore: Sendable {
    func get(_ key: String) throws -> Data?
    func set(_ key: String, value: Data) throws
    func delete(_ key: String) throws
}

struct MemorySecretStore: SecretStore {
    private final class Storage: @unchecked Sendable {
        private let lock = NSLock()
        private var items: [String: Data] = [:]

        func get(_ key: String) -> Data? {
            lock.lock()
            defer { lock.unlock() }
            return items[key]
        }

        func set(_ key: String, value: Data) {
            lock.lock()
            defer { lock.unlock() }
            items[key] = value
        }

        func delete(_ key: String) {
            lock.lock()
            defer { lock.unlock() }
            items.removeValue(forKey: key)
        }
    }

    private let storage = Storage()

    func get(_ key: String) throws -> Data? {
        storage.get(key)
    }

    func set(_ key: String, value: Data) throws {
        storage.set(key, value: value)
    }

    func delete(_ key: String) throws {
        storage.delete(key)
    }
}
