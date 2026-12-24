import AppKit
import ImageIO
import UniformTypeIdentifiers

struct Attachment: Identifiable {
    let id = UUID()
    let data: Data
    let jpeg: Bool
    let preview: CGImage
    var mime: String { jpeg ? "image/jpeg" : "image/png" }
    var filename: String { id.uuidString + (jpeg ? ".jpg" : ".png") }

    // 클립보드의 TIFF, PNG, 파일을 세 CLI가 모두 받을 수 있는 이미지로 만든다.
    init?(_ source: CGImageSource) {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true, kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: 2000,
        ]
        guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
        func encode(_ type: UTType) -> Data? {
            let buffer = NSMutableData()
            guard let writer = CGImageDestinationCreateWithData(buffer, type.identifier as CFString, 1, nil)
            else { return nil }
            CGImageDestinationAddImage(
                writer, image, [kCGImageDestinationLossyCompressionQuality: 0.88] as CFDictionary)
            return CGImageDestinationFinalize(writer) ? buffer as Data : nil
        }
        guard let png = encode(.png) else { return nil }
        jpeg = png.count > 4_500_000
        guard let bytes = jpeg ? encode(.jpeg) : png, bytes.count <= 5_000_000,
            let small = ChatImage.bytes(bytes).thumbnail(maxPixels: 144)
        else { return nil }
        data = bytes
        preview = small
    }

    // 일반 텍스트 붙여넣기는 기존 입력창에 맡긴다.
    static func read(_ board: NSPasteboard) -> [Attachment]? {
        let options: [NSPasteboard.ReadingOptionKey: Any] = [
            .urlReadingFileURLsOnly: true, .urlReadingContentsConformToTypes: [UTType.image.identifier],
        ]
        if let files = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL], !files.isEmpty {
            var results = [Attachment]()
            for url in files {
                guard let source = CGImageSourceCreateWithURL(url as CFURL, nil), let image = Attachment(source)
                else { return [] }
                results.append(image)
            }
            return results
        }
        guard let type = board.availableType(from: [.png, .tiff, NSPasteboard.PasteboardType(UTType.jpeg.identifier)])
        else { return nil }
        guard let data = board.data(forType: type), let source = CGImageSourceCreateWithData(data as CFData, nil),
            let image = Attachment(source)
        else { return [] }
        return [image]
    }
}
