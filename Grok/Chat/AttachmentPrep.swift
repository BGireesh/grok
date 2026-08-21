import CoreGraphics
import Foundation
import ImageIO
import PDFKit
import UniformTypeIdentifiers

enum AttachmentPrep {
    static let maxImageBytes = 20 * 1024 * 1024
    static let maxTextBytes = 1 * 1024 * 1024

    static func classify(url: URL, uti: String) -> AttachmentKind {
        let ext = url.pathExtension.lowercased()
        var tokens = Set(uti.split(separator: ",").map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() })
        tokens.formUnion(typeIdentifiers(for: url))
        if isPDF(tokens: tokens, ext: ext) { return .pdf }
        if isImage(tokens: tokens, ext: ext) { return .image }
        if isText(tokens: tokens, ext: ext) { return .text }
        return .other
    }

    static func validate(url: URL, kind: AttachmentKind, fileSize: Int) -> String? {
        switch kind {
        case .other:
            return "Can't attach \(url.lastPathComponent). This file type isn't supported."
        case .image:
            if fileSize > maxImageBytes {
                return "Image is too large (max 20 MB)."
            }
            return nil
        case .text:
            if fileSize > maxTextBytes {
                return "Text file is too large (max 1 MB)."
            }
            return nil
        case .pdf:
            return nil
        }
    }

    static func downscaleImageData(_ data: Data, maxLongEdge: CGFloat = 2048) -> Data {
        let options = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, options),
              let image = CGImageSourceCreateImageAtIndex(source, 0, options)
        else { return data }
        let width = CGFloat(image.width)
        let height = CGFloat(image.height)
        let longEdge = max(width, height)
        guard longEdge > maxLongEdge, width > 0, height > 0 else { return data }
        let scale = maxLongEdge / longEdge
        let newWidth = max(1, Int((width * scale).rounded(.down)))
        let newHeight = max(1, Int((height * scale).rounded(.down)))
        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: newWidth,
            height: newHeight,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return data }
        ctx.interpolationQuality = .high
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: newWidth, height: newHeight))
        guard let scaled = ctx.makeImage() else { return data }
        let uti = CGImageSourceGetType(source) ?? (UTType.png.identifier as CFString)
        let dest = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(dest, uti, 1, nil) else { return data }
        CGImageDestinationAddImage(destination, scaled, nil)
        guard CGImageDestinationFinalize(destination) else { return data }
        return dest as Data
    }

    static func extractPDFText(from data: Data) -> String? {
        guard let document = PDFDocument(data: data) else { return nil }
        var parts: [String] = []
        for index in 0..<document.pageCount {
            guard let page = document.page(at: index), let text = page.string else { continue }
            let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
            if !trimmed.isEmpty {
                parts.append(trimmed)
            }
        }
        let joined = parts.joined(separator: "\n")
        return joined.isEmpty ? nil : joined
    }

    static func mimeType(uti: String, filename: String) -> String {
        if let type = UTType(uti), let mime = type.preferredMIMEType, mime.hasPrefix("image/") {
            return mime
        }
        switch URL(fileURLWithPath: filename).pathExtension.lowercased() {
        case "jpg", "jpeg": return "image/jpeg"
        case "webp": return "image/webp"
        case "gif": return "image/gif"
        default: return "image/png"
        }
    }

    private static func typeIdentifiers(for url: URL) -> Set<String> {
        var ids: Set<String> = []
        if let values = try? url.resourceValues(forKeys: [.contentTypeKey, .typeIdentifierKey]) {
            if let type = values.contentType {
                ids.insert(type.identifier.lowercased())
                for superType in type.supertypes {
                    ids.insert(superType.identifier.lowercased())
                }
            }
            if let typeIdentifier = values.typeIdentifier {
                ids.insert(typeIdentifier.lowercased())
            }
        }
        if let type = UTType(filenameExtension: url.pathExtension) {
            ids.insert(type.identifier.lowercased())
            for superType in type.supertypes {
                ids.insert(superType.identifier.lowercased())
            }
        }
        return ids
    }

    private static func isImage(tokens: Set<String>, ext: String) -> Bool {
        if ["png", "jpg", "jpeg", "webp", "gif"].contains(ext) { return true }
        let imageUTIs: Set<String> = [
            "public.png",
            "public.jpeg",
            "public.gif",
            "com.compuserve.gif",
            "org.webmproject.webp",
            "public.webp",
        ]
        return !tokens.isDisjoint(with: imageUTIs)
    }

    private static func isPDF(tokens: Set<String>, ext: String) -> Bool {
        ext == "pdf" || tokens.contains("com.adobe.pdf") || tokens.contains("public.pdf")
    }

    private static func isText(tokens: Set<String>, ext: String) -> Bool {
        if ["txt", "md", "markdown", "json", "csv"].contains(ext) { return true }
        let textUTIs: Set<String> = [
            "public.plain-text",
            "public.utf8-plain-text",
            "public.utf16-plain-text",
            "net.daringfireball.markdown",
            "public.markdown",
            "public.json",
            "public.comma-separated-values",
            "public.delimited-values-text",
        ]
        return !tokens.isDisjoint(with: textUTIs)
    }
}
