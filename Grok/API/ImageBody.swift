import Foundation

enum ImageBody {
    static func encode(model: String, prompt: String, n: Int, aspectRatio: String) throws -> Data {
        try JSONSerialization.data(withJSONObject: [
            "model": model,
            "prompt": prompt,
            "n": n,
            "aspect_ratio": aspectRatio,
            "response_format": "b64_json",
        ])
    }
}
