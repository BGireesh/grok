import Foundation
import Testing
@testable import Grok

struct ImageBodyTests {
    @Test func encodesLockedImagineShape() throws {
        let data = try ImageBody.encode(
            model: "grok-imagine-image",
            prompt: "a cat",
            n: 1,
            aspectRatio: "16:9"
        )
        let obj = try JSONSerialization.jsonObject(with: data)
        let dict = try #require(obj as? [String: Any])
        #expect(Set(dict.keys) == ["model", "prompt", "n", "aspect_ratio", "response_format"])
        #expect(dict["model"] as? String == "grok-imagine-image")
        #expect(dict["prompt"] as? String == "a cat")
        #expect(dict["n"] as? Int == 1)
        #expect(dict["aspect_ratio"] as? String == "16:9")
        #expect(dict["response_format"] as? String == "b64_json")
    }

    @Test func passesThroughCountAndRatio() throws {
        let data = try ImageBody.encode(
            model: "grok-imagine-image",
            prompt: "a dog",
            n: 4,
            aspectRatio: "1:1"
        )
        let dict = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(dict["n"] as? Int == 4)
        #expect(dict["aspect_ratio"] as? String == "1:1")
    }
}
