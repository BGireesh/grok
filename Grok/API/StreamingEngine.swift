import Foundation

enum StreamEvent: Equatable, Sendable {
    case reasoningDelta(String)
    case textDelta(String)
    case searchStarted(kind: String)
    case citations([String])
    case encryptedReasoning(Data)
    case functionCall(name: String, callId: String, arguments: String)
    case completed
    case error(String)
}

enum StreamingEngine {
    static func events(from sseBytes: Data) -> [StreamEvent] {
        guard let text = String(data: sseBytes, encoding: .utf8) else { return [] }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        return normalized
            .components(separatedBy: "\n\n")
            .flatMap { events(fromFrame: Data($0.utf8)) }
    }

    static func consume<S: AsyncSequence>(
        _ chunks: S
    ) -> AsyncThrowingStream<StreamEvent, Error> where S.Element == Data, S: Sendable {
        AsyncThrowingStream { continuation in
            let task = Task {
                do {
                    var buffer = Data()
                    for try await chunk in chunks {
                        try Task.checkCancellation()
                        buffer.append(chunk)
                        let frames = extractFrames(from: &buffer)
                        for frame in frames {
                            for event in events(fromFrame: frame) {
                                continuation.yield(event)
                            }
                        }
                    }
                    if !buffer.isEmpty {
                        for event in events(fromFrame: buffer) {
                            continuation.yield(event)
                        }
                    }
                    continuation.finish()
                } catch is CancellationError {
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private static func extractFrames(from buffer: inout Data) -> [Data] {
        var frames: [Data] = []
        while let separator = firstSeparatorRange(in: buffer) {
            let before = buffer.count
            let frame = buffer.subdata(in: 0..<separator.lowerBound)
            buffer.removeSubrange(0..<separator.upperBound)
            if !frame.isEmpty {
                frames.append(frame)
            }
            if buffer.count >= before {
                break
            }
        }
        return frames
    }

    private static func firstSeparatorRange(in buffer: Data) -> Range<Int>? {
        let count = buffer.count
        guard count >= 2 else { return nil }
        var i = 0
        while i + 1 < count {
            if i + 3 < count,
               buffer[i] == 0x0D,
               buffer[i + 1] == 0x0A,
               buffer[i + 2] == 0x0D,
               buffer[i + 3] == 0x0A
            {
                return i..<(i + 4)
            }
            if buffer[i] == 0x0A, buffer[i + 1] == 0x0A {
                return i..<(i + 2)
            }
            i += 1
        }
        return nil
    }

    private static func events(fromFrame frame: Data) -> [StreamEvent] {
        guard let text = String(data: frame, encoding: .utf8) else { return [] }
        let normalized = text.replacingOccurrences(of: "\r\n", with: "\n")
        var dataLines: [String] = []
        for line in normalized.split(separator: "\n", omittingEmptySubsequences: false) {
            if line.hasPrefix("data:") {
                var value = line.dropFirst(5)
                if value.first == " " {
                    value = value.dropFirst()
                }
                dataLines.append(String(value))
            }
        }
        let payload = dataLines.joined(separator: "\n")
        guard !payload.isEmpty, payload != "[DONE]" else { return [] }
        guard
            let jsonData = payload.data(using: .utf8),
            let json = try? JSONSerialization.jsonObject(with: jsonData) as? [String: Any]
        else {
            return []
        }
        return events(fromJSON: json)
    }

    private static func events(fromJSON json: [String: Any]) -> [StreamEvent] {
        var events: [StreamEvent] = []
        if let encrypted = encryptedContent(in: json) {
            events.append(.encryptedReasoning(Data(encrypted.utf8)))
        }

        let type = json["type"] as? String ?? ""
        switch type {
        case "response.output_text.delta":
            if let delta = json["delta"] as? String {
                events.append(.textDelta(delta))
            }
        case "response.reasoning_text.delta", "response.reasoning.delta":
            if let delta = json["delta"] as? String {
                events.append(.reasoningDelta(delta))
            }
        case "response.web_search_call.in_progress", "response.web_search_call.added":
            events.append(.searchStarted(kind: "web"))
        case "response.x_search_call.in_progress", "response.x_search_call.added":
            events.append(.searchStarted(kind: "x"))
        case "response.output_text.annotation.added":
            if let url = annotationURL(in: json) {
                events.append(.citations([url]))
            }
        case "response.function_call_arguments.done":
            if let call = functionCall(in: json) {
                events.append(call)
            }
        case "response.completed":
            events.append(.completed)
        case "error":
            events.append(.error(errorMessage(in: json)))
        default:
            if type.contains("web_search_call.action.sources") {
                let urls = sourceURLs(in: json)
                if !urls.isEmpty {
                    events.append(.citations(urls))
                }
            } else if type == "response.output_item.added",
                      let item = json["item"] as? [String: Any],
                      let itemType = item["type"] as? String
            {
                if itemType == "web_search_call" {
                    events.append(.searchStarted(kind: "web"))
                } else if itemType == "x_search_call" {
                    events.append(.searchStarted(kind: "x"))
                } else if itemType == "function_call", let call = functionCall(in: item) {
                    events.append(call)
                }
            }
        }
        return events
    }

    private static func encryptedContent(in json: [String: Any]) -> String? {
        if let value = json["encrypted_content"] as? String, !value.isEmpty {
            return value
        }
        if let item = json["item"] as? [String: Any],
           let value = item["encrypted_content"] as? String,
           !value.isEmpty
        {
            return value
        }
        return nil
    }

    private static func annotationURL(in json: [String: Any]) -> String? {
        if let url = json["url"] as? String, !url.isEmpty {
            return url
        }
        if let annotation = json["annotation"] as? [String: Any],
           let url = annotation["url"] as? String,
           !url.isEmpty
        {
            return url
        }
        return nil
    }

    private static func sourceURLs(in json: [String: Any]) -> [String] {
        let raw: [Any]
        if let sources = json["sources"] as? [Any] {
            raw = sources
        } else if let action = json["action"] as? [String: Any], let sources = action["sources"] as? [Any] {
            raw = sources
        } else if let item = json["item"] as? [String: Any] {
            if let sources = item["sources"] as? [Any] {
                raw = sources
            } else if let action = item["action"] as? [String: Any], let sources = action["sources"] as? [Any] {
                raw = sources
            } else {
                return []
            }
        } else {
            return []
        }
        return raw.compactMap { item in
            if let url = item as? String { return url }
            if let dict = item as? [String: Any] { return dict["url"] as? String }
            return nil
        }
    }

    private static func functionCall(in json: [String: Any]) -> StreamEvent? {
        let name = json["name"] as? String ?? ""
        let callId = (json["call_id"] as? String) ?? (json["id"] as? String) ?? ""
        let arguments = json["arguments"] as? String ?? "{}"
        guard !name.isEmpty, !callId.isEmpty else { return nil }
        return .functionCall(name: name, callId: callId, arguments: arguments)
    }

    private static func errorMessage(in json: [String: Any]) -> String {
        if let message = json["message"] as? String { return message }
        if let error = json["error"] as? String { return error }
        if let error = json["error"] as? [String: Any], let message = error["message"] as? String {
            return message
        }
        return "error"
    }
}
