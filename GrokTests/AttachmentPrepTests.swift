import CoreGraphics
import CoreText
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import Grok

struct AttachmentPrepTests {
    @Test func classifyPNGAsImage() {
        let url = URL(fileURLWithPath: "/tmp/pic.png")
        #expect(AttachmentPrep.classify(url: url, uti: "public.png") == .image)
    }

    @Test func classifyTXTAsText() {
        let url = URL(fileURLWithPath: "/tmp/notes.txt")
        #expect(AttachmentPrep.classify(url: url, uti: "public.plain-text") == .text)
    }

    @Test func classifyPDFAsPDF() {
        let url = URL(fileURLWithPath: "/tmp/doc.pdf")
        #expect(AttachmentPrep.classify(url: url, uti: "com.adobe.pdf") == .pdf)
    }

    @Test func classifyZIPAsOtherAndValidateRejects() {
        let url = URL(fileURLWithPath: "/tmp/archive.zip")
        #expect(AttachmentPrep.classify(url: url, uti: "public.zip-archive") == .other)
        let reason = AttachmentPrep.validate(url: url, kind: .other, fileSize: 12)
        #expect(reason != nil)
        #expect(reason?.isEmpty == false)
    }

    @Test func oversizeImageReturnsError() {
        let url = URL(fileURLWithPath: "/tmp/huge.png")
        let reason = AttachmentPrep.validate(
            url: url,
            kind: .image,
            fileSize: AttachmentPrep.maxImageBytes + 1
        )
        #expect(reason != nil)
        #expect(reason?.isEmpty == false)
        #expect(
            AttachmentPrep.validate(url: url, kind: .image, fileSize: 1024) == nil
        )
    }

    @Test func oversizeTextReturnsError() {
        let url = URL(fileURLWithPath: "/tmp/huge.txt")
        let reason = AttachmentPrep.validate(
            url: url,
            kind: .text,
            fileSize: AttachmentPrep.maxTextBytes + 1
        )
        #expect(reason != nil)
        #expect(
            AttachmentPrep.validate(url: url, kind: .text, fileSize: 16) == nil
        )
    }

    @Test func extractPDFTextReadsHello() throws {
        let data = try helloPDFData()
        let text = try #require(AttachmentPrep.extractPDFText(from: data))
        #expect(text.localizedCaseInsensitiveContains("hello"))
    }

    @Test func extractPDFTextReturnsNilForGarbage() {
        #expect(AttachmentPrep.extractPDFText(from: Data("not a pdf".utf8)) == nil)
    }

    @Test func downscaleLeavesSmallImageBytesUnchanged() throws {
        let data = try makePNG(width: 32, height: 16)
        let out = AttachmentPrep.downscaleImageData(data)
        #expect(out == data)
    }

    @Test func downscaleShrinksLongEdgeTo2048() throws {
        let data = try makePNG(width: 3000, height: 1000)
        let out = AttachmentPrep.downscaleImageData(data)
        let size = try #require(pixelSize(out))
        #expect(max(size.width, size.height) == 2048)
        #expect(size.width == 2048)
        #expect(size.height == 682 || size.height == 683)
    }
}

private func makePNG(width: Int, height: Int) throws -> Data {
    let colorSpace = CGColorSpaceCreateDeviceRGB()
    guard let ctx = CGContext(
        data: nil,
        width: width,
        height: height,
        bitsPerComponent: 8,
        bytesPerRow: 0,
        space: colorSpace,
        bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
    ), let image = {
        ctx.setFillColor(red: 1, green: 0, blue: 0, alpha: 1)
        ctx.fill(CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }() else {
        throw AttachmentPrepTestError.image
    }
    let dest = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(
        dest,
        UTType.png.identifier as CFString,
        1,
        nil
    ) else {
        throw AttachmentPrepTestError.image
    }
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else {
        throw AttachmentPrepTestError.image
    }
    return dest as Data
}

private func pixelSize(_ data: Data) -> (width: Int, height: Int)? {
    guard let source = CGImageSourceCreateWithData(data as CFData, nil),
          let image = CGImageSourceCreateImageAtIndex(source, 0, nil)
    else { return nil }
    return (image.width, image.height)
}

private func helloPDFData() throws -> Data {
    let data = NSMutableData()
    guard let consumer = CGDataConsumer(data: data) else {
        throw AttachmentPrepTestError.pdf
    }
    var mediaBox = CGRect(x: 0, y: 0, width: 200, height: 200)
    guard let context = CGContext(consumer: consumer, mediaBox: &mediaBox, nil) else {
        throw AttachmentPrepTestError.pdf
    }
    context.beginPDFPage(nil)
    let path = CGMutablePath()
    path.addRect(CGRect(x: 20, y: 80, width: 160, height: 40))
    let framesetter = CTFramesetterCreateWithAttributedString(
        NSAttributedString(
            string: "hello",
            attributes: [
                .font: CTFontCreateWithName("Helvetica" as CFString, 24, nil),
                .foregroundColor: CGColor(gray: 0, alpha: 1),
            ]
        )
    )
    let frame = CTFramesetterCreateFrame(
        framesetter,
        CFRange(location: 0, length: 0),
        path,
        nil
    )
    CTFrameDraw(frame, context)
    context.endPDFPage()
    context.closePDF()
    return data as Data
}

private enum AttachmentPrepTestError: Error {
    case image
    case pdf
}
