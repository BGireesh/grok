import Foundation

struct ChatTurnInput: Sendable {
    var role: Role
    var text: String
    var status: MessageStatus
    var imageDataURLs: [String]
    var extraTextParts: [String]
    var encryptedReasoning: Data?
}

enum ResponsesBody {
    static func encode(
        model: String,
        effort: Effort?,
        searchEnabled: Bool,
        turns: [ChatTurnInput],
        functionTools: [ToolDefinition] = [],
        extraInput: [Any] = []
    ) throws -> Data {
        var body: [String: Any] = [
            "model": model,
            "stream": true,
        ]

        var include = ["reasoning.encrypted_content"]
        var tools: [Any] = []
        if searchEnabled {
            include.append("web_search_call.action.sources")
            tools.append(["type": "web_search"])
            tools.append(["type": "x_search"])
        }
        for tool in functionTools {
            var entry: [String: Any] = [
                "type": "function",
                "name": tool.name,
                "description": tool.description,
            ]
            if let schema = try? JSONSerialization.jsonObject(with: tool.jsonSchema) {
                entry["parameters"] = schema
            } else {
                entry["parameters"] = ["type": "object"]
            }
            tools.append(entry)
        }
        if !tools.isEmpty {
            body["tools"] = tools
        }
        body["include"] = include

        if let encoded = EffortRules.encode(effort: effort, modelID: model) {
            body["reasoning"] = ["effort": encoded]
        }

        var input: [Any] = []
        for turn in turns {
            if turn.role == .assistant, turn.status == .error, turn.text.isEmpty {
                continue
            }
            if turn.role == .assistant, let blob = turn.encryptedReasoning {
                let encrypted = String(data: blob, encoding: .utf8) ?? blob.base64EncodedString()
                input.append([
                    "type": "reasoning",
                    "encrypted_content": encrypted,
                    "summary": [Any](),
                ] as [String: Any])
            }
            input.append(messageObject(for: turn))
        }
        body["input"] = input + extraInput

        return try JSONSerialization.data(withJSONObject: body)
    }

    private static func messageObject(for turn: ChatTurnInput) -> [String: Any] {
        var content: [[String: Any]] = []
        let partType = turn.role == .assistant ? "output_text" : "input_text"
        if !turn.text.isEmpty || (turn.extraTextParts.isEmpty && turn.imageDataURLs.isEmpty) {
            content.append(["type": partType, "text": turn.text])
        }
        if turn.role != .assistant {
            for extra in turn.extraTextParts {
                content.append(["type": "input_text", "text": extra])
            }
            for url in turn.imageDataURLs {
                content.append(["type": "input_image", "image_url": url])
            }
        }
        return [
            "role": turn.role.rawValue,
            "content": content,
        ]
    }
}
