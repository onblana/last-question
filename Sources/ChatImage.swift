import Foundation
import ImageIO

enum ChatImage: Equatable, Sendable {
    case file(URL)
    case record(URL, Range<Int>, Int)
    case openCode(URL, String)
    case bytes(Data)

    static func local(_ link: String, folder: String) -> ChatImage? {
        let raw = link.trimmingCharacters(in: CharacterSet(charactersIn: "<>"))
        guard let url = URL(string: raw), let file = url.chatFile(in: folder) else { return nil }
        guard
            ["png", "jpg", "jpeg", "gif", "webp", "heic", "heif", "avif", "tif", "tiff", "bmp"].contains(
                file.pathExtension.lowercased())
        else { return nil }
        return .file(file)
    }

    private static func encoded(_ block: JSON) -> String? {
        let source = block.obj("source")
        if source.str("type") == "base64", source.str("media_type").hasPrefix("image/") {
            return source.str("data")
        }
        let url = block.str("image_url").isEmpty ? block.str("url") : block.str("image_url")
        guard url.hasPrefix("data:image/"), let start = url.range(of: ";base64,") else { return nil }
        return String(url[start.upperBound...])
    }

    static func attachments(_ message: JSON, file: URL, range: Range<Int>) -> [ChatImage] {
        guard let blocks = message["content"] as? [JSON] else { return [] }
        return blocks.enumerated().compactMap { index, block in
            switch block.str("type") {
            case "local_image", "localImage":
                let path = block.str("path")
                return path.hasPrefix("/") ? .file(URL(fileURLWithPath: path)) : nil
            case "input_image", "image", "Image":
                guard let value = encoded(block) else { return nil }
                // 압축 기록은 원본 파일에서 해당 줄만 다시 읽을 수 없다.
                if file.pathExtension == "zst" {
                    return Data(base64Encoded: value).map(ChatImage.bytes)
                }
                return .record(file, range, index)
            default: return nil
            }
        }
    }

    // 전체 대화의 이미지 데이터를 메모리에 보관하지 않고 표시할 때 한 줄만 읽는다.
    private func data() throws -> Data? {
        switch self {
        case .file(let url):
            let info = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
            guard info.isRegularFile == true, let size = info.fileSize, size <= 64 * 1024 * 1024 else { return nil }
            return try Data(contentsOf: url, options: .mappedIfSafe)
        case .bytes(let data): return data
        case .openCode(let database, let id):
            guard let part = Library.imagePart(database, id: id) else { return nil }
            if let value = Self.encoded(part) { return Data(base64Encoded: value) }
            return try Self.local(part.str("url"), folder: "")?.data()
        case .record(let url, let range, let index):
            let handle = try FileHandle(forReadingFrom: url)
            defer { try? handle.close() }
            try handle.seek(toOffset: UInt64(range.lowerBound))
            guard let row = try handle.read(upToCount: range.count),
                let json = try JSONSerialization.jsonObject(with: row) as? JSON
            else { return nil }
            let payload = json.obj("payload")
            let message = json["message"] ?? payload["item"] ?? payload
            guard let blocks = (message as? JSON)?["content"] as? [JSON], blocks.indices.contains(index),
                let value = Self.encoded(blocks[index])
            else { return nil }
            return Data(base64Encoded: value)
        }
    }

    func thumbnail(maxPixels: Int) -> CGImage? {
        guard let data = try? data(), let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixels,
            kCGImageSourceShouldCacheImmediately: true,
        ]
        return CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary)
    }
}

enum ChatPart: Equatable {
    case text(String)
    case image(ChatImage, String)

    // 코드 예시 안의 이미지 문법과 일반 링크는 원문 그대로 둔다.
    private static let pattern = try! NSRegularExpression(
        pattern: #"(?s)(`+|~{3,}).*?\1|(?<!\\)!\[([^\]\n]*)\]\((<[^>\n]+>|(?:[^()\n]|\([^()\n]*\))+)\)"#)

    static func split(_ text: String, folder: String) -> [ChatPart] {
        guard text.contains("![") else { return text.isEmpty ? [] : [.text(text)] }
        var parts = [ChatPart]()
        var start = text.startIndex
        func appendText(until end: String.Index) {
            let body = String(text[start..<end]).trimmingCharacters(in: .newlines)
            if !body.isEmpty { parts.append(.text(body)) }
        }
        for match in pattern.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
            guard let alt = Range(match.range(at: 2), in: text), let path = Range(match.range(at: 3), in: text),
                let span = Range(match.range, in: text), let image = ChatImage.local(String(text[path]), folder: folder)
            else { continue }
            appendText(until: span.lowerBound)
            parts.append(.image(image, String(text[alt])))
            start = span.upperBound
        }
        appendText(until: text.endIndex)
        return parts
    }
}
