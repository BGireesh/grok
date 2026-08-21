import Foundation
import Testing
@testable import Grok

struct ResponsesBodyTests {
    @Test func encodesLockedChatShapeWithoutSearch() throws {
        let data = try ResponsesBody.encode(
            model: "grok-4.6",
            effort: .high,
            searchEnabled: false,
            turns: [
                ChatTurnInput(
                    role: .user,
                    text: "Hi",
                    status: .complete,
                    imageDataURLs: [],
                    extraTextParts: [],
                    encryptedReasoning: nil
                ),
            ]
        )
        let obj = try jsonObject(data)
        #expect(obj["model"] as? String == "grok-4.6")
        #expect(obj["stream"] as? Bool == true)
        #expect(obj["store_messages"] == nil)
        #expect(obj["store"] == nil)
        #expect(obj["tools"] == nil)

        let include = try #require(obj["include"] as? [String])
        #expect(include == ["reasoning.encrypted_content"])

        let reasoning = try #require(obj["reasoning"] as? [String: Any])
        #expect(reasoning["effort"] as? String == "high")

        let input = try #require(obj["input"] as? [Any])
        #expect(input.count == 1)
        let turn = try #require(input[0] as? [String: Any])
        #expect(turn["role"] as? String == "user")
        let content = try #require(turn["content"] as? [Any])
        #expect(content.count == 1)
        let part = try #require(content[0] as? [String: Any])
        #expect(part["type"] as? String == "input_text")
        #expect(part["text"] as? String == "Hi")
    }

    @Test func searchEnabledAddsToolsAndSourcesInclude() throws {
        let data = try ResponsesBody.encode(
            model: "grok-4.6",
            effort: .high,
            searchEnabled: true,
            turns: [
                ChatTurnInput(
                    role: .user,
                    text: "news",
                    status: .complete,
                    imageDataURLs: [],
                    extraTextParts: [],
                    encryptedReasoning: nil
                ),
            ]
        )
        let obj = try jsonObject(data)
        let include = try #require(obj["include"] as? [String])
        #expect(include == ["reasoning.encrypted_content", "web_search_call.action.sources"])

        let tools = try #require(obj["tools"] as? [Any])
        #expect(tools.count == 2)
        let web = try #require(tools[0] as? [String: Any])
        let x = try #require(tools[1] as? [String: Any])
        #expect(web["type"] as? String == "web_search")
        #expect(x["type"] as? String == "x_search")
        #expect(obj["store_messages"] == nil)
    }

    @Test func skipsEmptyErrorAssistantButKeepsPartialError() throws {
        let data = try ResponsesBody.encode(
            model: "grok-4.6",
            effort: .high,
            searchEnabled: false,
            turns: [
                ChatTurnInput(role: .user, text: "Hi", status: .complete, imageDataURLs: [], extraTextParts: [], encryptedReasoning: nil),
                ChatTurnInput(role: .assistant, text: "", status: .error, imageDataURLs: [], extraTextParts: [], encryptedReasoning: nil),
                ChatTurnInput(role: .assistant, text: "partial", status: .error, imageDataURLs: [], extraTextParts: [], encryptedReasoning: nil),
                ChatTurnInput(role: .user, text: "again", status: .complete, imageDataURLs: [], extraTextParts: [], encryptedReasoning: nil),
            ]
        )
        let obj = try jsonObject(data)
        let input = try #require(obj["input"] as? [Any])
        #expect(input.count == 3)
        let roles = input.compactMap { ($0 as? [String: Any])?["role"] as? String }
        #expect(roles == ["user", "assistant", "user"])
        let assistant = try #require(input[1] as? [String: Any])
        let content = try #require(assistant["content"] as? [Any])
        let part = try #require(content[0] as? [String: Any])
        #expect(part["type"] as? String == "output_text")
        #expect(part["text"] as? String == "partial")
    }

    @Test func omitsReasoningForUnknownModel() throws {
        let data = try ResponsesBody.encode(
            model: "grok-build-0.1",
            effort: .high,
            searchEnabled: false,
            turns: [
                ChatTurnInput(role: .user, text: "Hi", status: .complete, imageDataURLs: [], extraTextParts: [], encryptedReasoning: nil),
            ]
        )
        let obj = try jsonObject(data)
        #expect(obj["reasoning"] == nil)
        #expect(obj["store_messages"] == nil)
        let include = try #require(obj["include"] as? [String])
        #expect(include == ["reasoning.encrypted_content"])
    }

    @Test func userImagesAndExtraTextBecomeContentParts() throws {
        let data = try ResponsesBody.encode(
            model: "grok-4.6",
            effort: .high,
            searchEnabled: false,
            turns: [
                ChatTurnInput(
                    role: .user,
                    text: "see",
                    status: .complete,
                    imageDataURLs: ["data:image/png;base64,AAA"],
                    extraTextParts: ["FILE: notes.txt\nhello"],
                    encryptedReasoning: nil
                ),
            ]
        )
        let obj = try jsonObject(data)
        let input = try #require(obj["input"] as? [Any])
        let turn = try #require(input[0] as? [String: Any])
        let content = try #require(turn["content"] as? [Any])
        #expect(content.count == 3)
        let text = try #require(content[0] as? [String: Any])
        let extra = try #require(content[1] as? [String: Any])
        let image = try #require(content[2] as? [String: Any])
        #expect(text["type"] as? String == "input_text")
        #expect(text["text"] as? String == "see")
        #expect(extra["type"] as? String == "input_text")
        #expect(extra["text"] as? String == "FILE: notes.txt\nhello")
        #expect(image["type"] as? String == "input_image")
        #expect(image["image_url"] as? String == "data:image/png;base64,AAA")
    }

    @Test func assistantEncryptedReasoningIsReplayedAsReasoningItem() throws {
        let data = try ResponsesBody.encode(
            model: "grok-4.6",
            effort: .high,
            searchEnabled: false,
            turns: [
                ChatTurnInput(role: .user, text: "q", status: .complete, imageDataURLs: [], extraTextParts: [], encryptedReasoning: nil),
                ChatTurnInput(
                    role: .assistant,
                    text: "42",
                    status: .complete,
                    imageDataURLs: [],
                    extraTextParts: [],
                    encryptedReasoning: Data("enc-blob".utf8)
                ),
            ]
        )
        let obj = try jsonObject(data)
        let input = try #require(obj["input"] as? [Any])
        #expect(input.count == 3)
        let reasoning = try #require(input[1] as? [String: Any])
        #expect(reasoning["type"] as? String == "reasoning")
        #expect(reasoning["encrypted_content"] as? String == "enc-blob")
        let assistant = try #require(input[2] as? [String: Any])
        #expect(assistant["role"] as? String == "assistant")
        let content = try #require(assistant["content"] as? [Any])
        let part = try #require(content[0] as? [String: Any])
        #expect(part["type"] as? String == "output_text")
        #expect(part["text"] as? String == "42")
    }

    @Test func functionToolsMergeWithSearchTools() throws {
        let schema = Data(#"{"type":"object"}"#.utf8)
        let data = try ResponsesBody.encode(
            model: "grok-4.6",
            effort: .high,
            searchEnabled: true,
            turns: [
                ChatTurnInput(
                    role: .user,
                    text: "hi",
                    status: .complete,
                    imageDataURLs: [],
                    extraTextParts: [],
                    encryptedReasoning: nil
                ),
            ],
            functionTools: [
                ToolDefinition(name: "hubspot__search", description: "search", jsonSchema: schema),
            ]
        )
        let obj = try jsonObject(data)
        let tools = try #require(obj["tools"] as? [Any])
        #expect(tools.count == 3)
        let fn = try #require(tools[2] as? [String: Any])
        #expect(fn["type"] as? String == "function")
        #expect(fn["name"] as? String == "hubspot__search")
    }
}

private func jsonObject(_ data: Data) throws -> [String: Any] {
    let obj = try JSONSerialization.jsonObject(with: data)
    return try #require(obj as? [String: Any])
}
