import Foundation

struct GeneratedImageRef: Equatable, Sendable {
    var b64JSON: String?
    var url: String?
}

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

    static func parse(_ data: Data) throws -> [GeneratedImageRef] {
        let obj = try JSONSerialization.jsonObject(with: data)
        guard let dict = obj as? [String: Any] else {
            throw XAIError.server(status: 200, message: "Invalid image response.")
        }
        let items = dict["data"] as? [Any] ?? []
        return items.compactMap { item in
            guard let item = item as? [String: Any] else { return nil }
            let b64 = item["b64_json"] as? String
            let url = item["url"] as? String
            let hasB64 = !(b64 ?? "").isEmpty
            let hasURL = !(url ?? "").isEmpty
            guard hasB64 || hasURL else { return nil }
            return GeneratedImageRef(b64JSON: hasB64 ? b64 : nil, url: hasURL ? url : nil)
        }
    }
}
