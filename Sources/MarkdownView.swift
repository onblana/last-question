import SwiftUI

struct MarkdownMessage: View, Equatable {
    let source: String
    let folder: String

    var body: some View {
        let blocks = MarkdownBlock.parse(source)
        VStack(alignment: .leading, spacing: 0) {
            ForEach(blocks.indices, id: \.self) { i in
                let block = blocks[i]
                HStack(alignment: .top, spacing: 8) {
                    if let marker = block.marker {
                        Text(verbatim: marker).monospacedDigit().fixedSize().frame(minWidth: 14, alignment: .trailing)
                    }
                    content(block)
                }
                .padding(.leading, block.quoted ? 12 : 0)
                .overlay(alignment: .leading) {
                    if block.quoted { RoundedRectangle(cornerRadius: 2).fill(Ink.accent).frame(width: 3) }
                }
                .padding(.leading, CGFloat(max(0, block.depth - 1)) * 18)
                .padding(.top, i == 0 ? 0 : block.depth > 0 && blocks[i - 1].depth > 0 ? 5 : 13)
            }
        }.font(.system(size: 14)).frame(maxWidth: .infinity, alignment: .leading)
            .tint(Ink.accent)
            .environment(
                \.openURL,
                OpenURLAction { url in
                    if url.isFileURL {
                        NSWorkspace.shared.activateFileViewerSelecting([url])
                        return .handled
                    }
                    return ["https", "http"].contains(url.scheme?.lowercased() ?? "") ? .systemAction : .discarded
                })
    }

    @ViewBuilder private func content(_ block: MarkdownBlock) -> some View {
        switch block.kind {
        case .paragraph: inline(block.body)
        case .heading(let level):
            inline(block.body).font(.system(size: level == 1 ? 22 : level == 2 ? 19 : 16, weight: .semibold))
                .accessibilityAddTraits(.isHeader)
        case .divider: Rule()
        case .table(let table): tableView(table)
        case .code(let language): CodeSnippet(language: language, code: String(block.body.characters))
        }
    }

    private func inline(_ body: AttributedString) -> some View {
        let spans = MarkdownSpan.split(body, folder: folder)
        return VStack(alignment: .leading, spacing: 7) {
            ForEach(spans.indices, id: \.self) { index in
                switch spans[index] {
                case .text(let text):
                    Text(styled(text)).lineSpacing(5).textSelection(.enabled).fixedSize(
                        horizontal: false, vertical: true)
                case .image(let source, let label):
                    ChatPicture(source: source, label: label)
                }
            }
        }
    }

    private func styled(_ text: AttributedString) -> AttributedString {
        var result = text
        for run in text.runs {
            if run.inlinePresentationIntent?.contains(.code) == true {
                result[run.range].font = .system(size: 13, design: .monospaced)
                result[run.range].backgroundColor = Ink.field
            }
            if run.link != nil {
                result[run.range].foregroundColor = Ink.accent
                result[run.range].underlineStyle = .single
            }
        }
        return result
    }

    private func tableView(_ table: MarkdownTable) -> some View {
        ScrollView(.horizontal) {
            VStack(alignment: .leading, spacing: 0) {
                ForEach(table.rows.keys.sorted(), id: \.self) { row in
                    if row != 0 { Rule() }
                    HStack(alignment: .top, spacing: 0) {
                        ForEach(table.columns.indices, id: \.self) { col in
                            let align = table.columns[col].alignment
                            inline(table.rows[row]?[col] ?? AttributedString())
                                .frame(
                                    maxWidth: .infinity,
                                    alignment: align == .right ? .trailing : align == .center ? .center : .leading
                                )
                                .padding(.horizontal, 12).padding(.vertical, 9)
                        }
                    }
                    .fontWeight(row == 0 ? .semibold : nil)
                    .background(row == 0 ? Ink.field : Color.clear)
                }
            }
            .containerRelativeFrame(.horizontal) { width, _ in max(width, CGFloat(table.columns.count) * 112) }
            .clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.border))
        }
    }
}

private struct CodeSnippet: View {
    let language: String
    let code: String
    @LocalState private var copied = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text(verbatim: language.isEmpty ? "코드" : language).lineLimit(1)
                Spacer()
                Button {
                    copyText(code)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
                } label: {
                    Label(copied ? "복사됨" : "코드 복사", systemImage: copied ? "checkmark" : "doc.on.doc")
                }.buttonStyle(.plain)
            }.font(.system(size: 12)).foregroundStyle(Ink.muted).padding(10).background(Ink.field)
            Rule()
            ScrollView(.horizontal) {
                Text(verbatim: code.hasSuffix("\n") ? String(code.dropLast()) : code)
                    .font(.system(size: 13, design: .monospaced)).lineSpacing(4)
                    .textSelection(.enabled).fixedSize().padding(12)
            }
        }.background(Ink.side).clipShape(RoundedRectangle(cornerRadius: 8))
            .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Ink.border))
    }
}
