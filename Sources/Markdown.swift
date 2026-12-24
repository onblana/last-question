import Foundation

extension URL {
    func chatFile(in folder: String) -> URL? {
        guard host?.isEmpty != false, scheme == nil || isFileURL,
            !path.isEmpty, !path.hasPrefix("//")
        else { return nil }
        let expanded = (path as NSString).expandingTildeInPath
        guard expanded.hasPrefix("/") || (!isFileURL && folder.hasPrefix("/")) else { return nil }
        return URL(fileURLWithPath: expanded, relativeTo: URL(fileURLWithPath: folder, isDirectory: true))
            .standardizedFileURL
    }
}

// 표의 빈 칸에는 속성 범위가 없으므로 순서 대신 행과 열 번호로 배치한다.
struct MarkdownTable {
    let id: Int
    let columns: [PresentationIntent.TableColumn]
    var rows: [Int: [Int: AttributedString]] = [:]
}

struct MarkdownBlock {
    enum Kind {
        case paragraph
        case heading(Int)
        case code(String)
        case divider
        case table(MarkdownTable)
    }
    var kind: Kind
    var body = AttributedString()
    var marker: String?
    var depth = 0
    var quoted = false

    static func parse(_ source: String) -> [MarkdownBlock] {
        guard !source.isEmpty else { return [] }
        let fallback = [MarkdownBlock(kind: .paragraph, body: AttributedString(source))]
        guard
            let doc = try? AttributedString(
                markdown: source,
                options: .init(
                    interpretedSyntax: .full, failurePolicy: .returnPartiallyParsedIfPossible)), !doc.characters.isEmpty
        else { return fallback }

        var blocks = [MarkdownBlock]()
        var table: MarkdownTable?
        var seenItems = Set<Int>()
        func finishTable() {
            if let current = table {
                blocks.append(MarkdownBlock(kind: .table(current)))
                table = nil
            }
        }
        for (intent, range) in doc.runs[\.presentationIntent] {
            let path = intent?.components ?? []
            var value = AttributedString(doc[range])
            value.presentationIntent = nil
            if case .tableCell(let column) = path.first?.kind,
                let parent = path.first(where: {
                    if case .table = $0.kind { return true }
                    return false
                }),
                case .table(let columns) = parent.kind
            {
                if table?.id != parent.identity {
                    finishTable()
                    table = MarkdownTable(id: parent.identity, columns: columns)
                }
                var row = 0
                if case .tableRow(let index) = path.dropFirst().first?.kind { row = index }
                table?.rows[row, default: [:]][column] = value
                continue
            }
            finishTable()
            var block = MarkdownBlock(kind: .paragraph, body: value)
            switch path.first?.kind {
            case .header(let level): block.kind = .heading(level)
            case .thematicBreak: block.kind = .divider
            case .codeBlock(let language): block.kind = .code(language ?? "")
            default: break
            }
            for (index, component) in path.enumerated() {
                switch component.kind {
                case .blockQuote: block.quoted = true
                case .listItem(let ordinal):
                    if block.depth == 0, seenItems.insert(component.identity).inserted {
                        if case .orderedList = path.dropFirst(index + 1).first?.kind {
                            block.marker = "\(ordinal)."
                        } else {
                            block.marker = "•"
                        }
                    }
                    block.depth += 1
                default: break
                }
            }
            blocks.append(block)
        }
        finishTable()
        return blocks
    }
}

enum MarkdownSpan {
    case text(AttributedString)
    case image(ChatImage, String)

    static func split(_ value: AttributedString, folder: String) -> [MarkdownSpan] {
        var result = [MarkdownSpan]()
        var text = AttributedString()
        func flush() {
            if !text.characters.isEmpty {
                result.append(.text(text))
                text = AttributedString()
            }
        }
        for run in value.runs {
            var piece = AttributedString(value[run.range])
            if let url = run.imageURL {
                let alt = String(piece.characters).replacingOccurrences(of: "\u{FFFC}", with: "")
                if let image = ChatImage.local(url.absoluteString, folder: folder) {
                    flush()
                    result.append(.image(image, alt))
                    continue
                }
                // 원격 이미지는 접속하지 않고 사용자가 선택할 수 있는 링크로만 표시한다.
                piece = AttributedString(alt.isEmpty ? "이미지" : alt)
                piece.link = url
            }
            if run.inlinePresentationIntent?.contains(.softBreak) == true { piece = AttributedString("\n") }
            if let link = piece.link { piece.link = destination(link, folder: folder) }
            text.append(piece)
        }
        flush()
        return result
    }

    static func destination(_ link: URL, folder: String) -> URL? {
        if ["https", "http"].contains(link.scheme?.lowercased() ?? "") { return link }
        return link.chatFile(in: folder)
    }
}
