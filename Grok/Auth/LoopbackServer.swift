import Foundation
import Network

final class LoopbackServer: @unchecked Sendable {
    private let queue = DispatchQueue(label: "com.gireeshb.Grok.loopback")
    private var listener: NWListener?
    private var assignedPort: UInt16 = 0
    private var pendingURL: URL?
    private var waiter: CheckedContinuation<URL, Error>?

    deinit {
        listener?.cancel()
    }

    func start() throws -> URL {
        let parameters = NWParameters.tcp
        parameters.allowLocalEndpointReuse = true
        parameters.requiredInterfaceType = .loopback
        parameters.requiredLocalEndpoint = NWEndpoint.hostPort(
            host: NWEndpoint.Host("127.0.0.1"),
            port: 0
        )

        let listener: NWListener
        do {
            listener = try NWListener(using: parameters)
        } catch {
            do {
                let fallback = NWParameters.tcp
                fallback.requiredInterfaceType = .loopback
                listener = try NWListener(using: fallback, on: 0)
            } catch {
                throw AuthError.transport("loopback bind failed")
            }
        }

        let ready = DispatchSemaphore(value: 0)
        let box = ReadyBox()

        listener.stateUpdateHandler = { state in
            switch state {
            case .ready:
                box.port = listener.port?.rawValue ?? 0
                ready.signal()
            case .failed(let error):
                box.error = error
                ready.signal()
            default:
                break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.handle(connection)
        }
        listener.start(queue: queue)

        if ready.wait(timeout: .now() + 5) == .timedOut {
            listener.cancel()
            throw AuthError.transport("loopback bind timed out")
        }
        if box.error != nil {
            listener.cancel()
            throw AuthError.transport("loopback bind failed")
        }
        guard box.port != 0 else {
            listener.cancel()
            throw AuthError.transport("loopback has no port")
        }

        queue.sync {
            self.listener = listener
            self.assignedPort = box.port
            self.pendingURL = nil
            self.waiter = nil
        }
        return URL(string: "http://127.0.0.1:\(box.port)/callback")!
    }

    func waitForCode(expectedState: String, timeout: TimeInterval = 300) async throws -> String {
        let url: URL
        do {
            url = try await nextCallbackURL(timeout: timeout)
        } catch {
            stopListening()
            throw error
        }
        return try CallbackParser.parse(url: url, expectedState: expectedState)
    }

    func cancel() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopListeningLocked()
            self.takeWaiter()?.resume(throwing: AuthError.cancelled)
        }
    }

    private func nextCallbackURL(timeout: TimeInterval) async throws -> URL {
        try await withThrowingTaskGroup(of: URL.self) { group in
            group.addTask { try await self.awaitPendingURL() }
            group.addTask {
                let nanos = UInt64(max(timeout, 0) * 1_000_000_000)
                try await Task.sleep(nanoseconds: nanos)
                throw AuthError.timedOut
            }
            do {
                let url = try await group.next()!
                group.cancelAll()
                return url
            } catch {
                group.cancelAll()
                throw error
            }
        }
    }

    private func awaitPendingURL() async throws -> URL {
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                queue.async { [weak self] in
                    guard let self else {
                        continuation.resume(throwing: AuthError.cancelled)
                        return
                    }
                    if let pending = self.pendingURL {
                        self.pendingURL = nil
                        continuation.resume(returning: pending)
                        return
                    }
                    self.takeWaiter()?.resume(throwing: AuthError.cancelled)
                    self.waiter = continuation
                }
            }
        } onCancel: { [weak self] in
            guard let self else { return }
            self.queue.async {
                self.takeWaiter()?.resume(throwing: AuthError.cancelled)
            }
        }
    }

    private func handle(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, accumulated: Data())
    }

    private func receive(_ connection: NWConnection, accumulated: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else {
                connection.cancel()
                return
            }
            var buffer = accumulated
            if let data {
                buffer.append(data)
            }
            if let end = headerEnd(in: buffer) {
                let headerData = Data(buffer.prefix(end))
                self.finish(connection: connection, headerData: headerData)
                return
            }
            if isComplete || error != nil {
                self.respond(connection, status: 400, body: Data("Bad Request".utf8))
                return
            }
            self.receive(connection, accumulated: buffer)
        }
    }

    private func finish(connection: NWConnection, headerData: Data) {
        guard let url = requestURL(from: headerData), url.path == "/callback" else {
            respond(connection, status: 404, body: Data("Not Found".utf8))
            return
        }
        if let waiter = takeWaiter() {
            waiter.resume(returning: url)
        } else {
            pendingURL = url
        }
        stopListeningLocked()
        respond(connection, status: 200, body: htmlPage())
    }

    private func requestURL(from headerData: Data) -> URL? {
        guard let text = String(data: headerData, encoding: .utf8) else { return nil }
        let firstLine = text.split(whereSeparator: \.isNewline).first.map(String.init) ?? ""
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else { return nil }
        let pathAndQuery = String(parts[1])
        return URL(string: "http://127.0.0.1:\(assignedPort)\(pathAndQuery)")
    }

    private func respond(_ connection: NWConnection, status: Int, body: Data) {
        let reason: String
        switch status {
        case 200: reason = "OK"
        case 404: reason = "Not Found"
        default: reason = "Bad Request"
        }
        let header = "HTTP/1.1 \(status) \(reason)\r\nContent-Type: text/html; charset=utf-8\r\nContent-Length: \(body.count)\r\nConnection: close\r\n\r\n"
        var payload = Data(header.utf8)
        payload.append(body)
        connection.send(content: payload, completion: .contentProcessed { _ in
            connection.cancel()
        })
    }

    private func htmlPage() -> Data {
        Data("<!DOCTYPE html><html><body>You can close this window</body></html>".utf8)
    }

    private func stopListening() {
        queue.async { [weak self] in
            self?.stopListeningLocked()
        }
    }

    private func stopListeningLocked() {
        listener?.cancel()
        listener = nil
    }

    private func takeWaiter() -> CheckedContinuation<URL, Error>? {
        let current = waiter
        waiter = nil
        return current
    }
}

private final class ReadyBox: @unchecked Sendable {
    var port: UInt16 = 0
    var error: Error?
}

private func headerEnd(in data: Data) -> Int? {
    let crlf = Data("\r\n\r\n".utf8)
    let lf = Data("\n\n".utf8)
    if let range = data.range(of: crlf) {
        return range.upperBound
    }
    if let range = data.range(of: lf) {
        return range.upperBound
    }
    return nil
}
