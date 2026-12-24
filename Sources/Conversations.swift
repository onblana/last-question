import SwiftUI

struct NewSession: View {
    @EnvironmentObject var store: Store
    var body: some View {
        Menu {
            ForEach(Agent.allCases) { a in
                Button {
                    store.newChat(a)
                } label: {
                    Label(a.title, systemImage: a.symbol)
                }
            }
        } label: {
            Image(systemName: "square.and.pencil").font(.system(size: 15)).frame(width: 24, height: 24)
        }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().help("새 세션")
    }
}
struct Sessions: View {
    @EnvironmentObject var store: Store
    @FocusState private var search: Bool
    @LocalState private var hover: String?
    var body: some View {
        let list = store.list
        VStack(spacing: 0) {
            HStack(spacing: 7) {
                Text(store.agent?.title ?? "모든 세션").font(.system(size: 14, weight: .semibold))
                Text("\(list.count)").foregroundStyle(Ink.muted)
                Spacer()
                NewSession()
            }.frame(height: 47).padding(.horizontal, 15)
            HStack(spacing: 7) {
                Image(systemName: "magnifyingglass").foregroundStyle(Ink.muted)
                TextField("세션, 폴더, 모델 검색", text: $store.query).textFieldStyle(.plain).focused($search)
                if !store.query.isEmpty {
                    Button {
                        store.query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }.buttonStyle(.plain)
                } else {
                    Text("⌘K").foregroundStyle(Ink.muted).font(.caption)
                }
            }.padding(9).background(Ink.field, in: RoundedRectangle(cornerRadius: 7)).padding(.horizontal, 12).padding(
                .bottom, 10
            )
            .onChange(of: store.searchFocus) { search = true }
            Rule()
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 3) {
                    ForEach(store.conversations.keys.sorted(), id: \.self) { id in
                        if let job = store.conversations[id], store.agent == nil || store.agent == job.agent,
                            store.session(id) == nil || job.running || !job.queued.isEmpty || !job.error.isEmpty
                                || job.hasDraft
                        {
                            Button {
                                store.select(id)
                            } label: {
                                HStack {
                                    Mark(agent: job.agent)
                                    Text(
                                        job.running
                                            ? "응답 중"
                                            : !job.error.isEmpty ? "실행 확인" : !job.queued.isEmpty ? "대기열" : "작성 중"
                                    ).fontWeight(
                                        .medium)
                                    Text(job.folder.folderName).lineLimit(1).foregroundStyle(Ink.muted)
                                    Spacer()
                                    if job.running {
                                        ProgressView().controlSize(.mini)
                                    } else if job.uid == nil {
                                        Image(systemName: "xmark").foregroundStyle(Ink.muted).onTapGesture {
                                            store.conversations[id] = nil
                                            for i in store.slots.indices where store.slots[i] == id {
                                                store.slots[i] = ""
                                            }
                                        }
                                    }
                                }.padding(9).background(Ink.field, in: RoundedRectangle(cornerRadius: 6))
                            }.buttonStyle(.plain)
                        }
                    }
                    if list.isEmpty {
                        Text(store.loading ? "기록 읽는 중…" : store.query.isEmpty ? "저장된 세션이 없습니다." : "검색 결과가 없습니다.")
                            .foregroundStyle(Ink.muted).padding()
                    }
                    ForEach(list) { s in
                        let active = store.slots[store.focus] == s.id
                        Button {
                            store.select(s.id)
                        } label: {
                            HStack(alignment: .top, spacing: 9) {
                                Mark(agent: s.agent, size: 23)
                                VStack(alignment: .leading, spacing: 7) {
                                    HStack(spacing: 5) {
                                        Text(s.name).lineLimit(1).font(.system(size: 13, weight: .medium))
                                        Spacer(minLength: 1)
                                        Text(
                                            Calendar.current.isDateInToday(s.updated)
                                                ? s.updated.clock : s.updated.dayLabel
                                        ).foregroundStyle(Ink.muted).font(.system(size: 10.5))
                                    }
                                    HStack(spacing: 4) {
                                        Image(systemName: "folder").font(.system(size: 10))
                                        Text(s.cwd.folderName).lineLimit(1).truncationMode(.middle)
                                        Spacer()
                                        if !s.usage.isEmpty { Text(s.tokens.total.compact).monospacedDigit() }
                                    }.font(.system(size: 11)).foregroundStyle(Ink.muted)
                                }
                            }.padding(.horizontal, 10).padding(.vertical, 11)
                                .background(
                                    active ? Ink.selection : hover == s.id ? Ink.field : Color.clear,
                                    in: RoundedRectangle(cornerRadius: 7)
                                )
                                .contentShape(Rectangle())
                        }.buttonStyle(.plain).onHover { hover = $0 ? s.id : nil }.help(
                            "\(s.name)\n\(s.cwd)\n\(s.model)"
                        )
                        .contextMenu {
                            Button("새 분할에서 열기") {
                                if store.panels < 4 {
                                    store.layout(store.panels * 2)
                                    store.showList = false
                                }
                                store.focus = store.panels - 1
                                store.select(s.id)
                            }
                            Button("세션 ID 복사") { copyText(s.uid) }
                        }
                    }
                }.padding(7)
            }
            Rule()
            HStack {
                if store.loading {
                    ProgressView().controlSize(.mini)
                    Text("기록 집계 중")
                } else if let err = store.snapshot.errors.first {
                    Button {
                        store.alert = store.snapshot.errors.joined(separator: "\n")
                    } label: {
                        Label(err, systemImage: "exclamationmark.triangle").lineLimit(1)
                    }.buttonStyle(.plain).foregroundStyle(Ink.warm)
                } else {
                    Circle().fill(Ink.green).frame(width: 6, height: 6)
                    Text("자동 갱신 · 5초")
                    Spacer()
                    Text(store.checked?.clock ?? "—")
                }
            }.font(.system(size: 11)).foregroundStyle(Ink.muted).padding(.horizontal, 15).frame(
                maxWidth: .infinity, alignment: .leading
            ).frame(height: 38)
        }.frame(width: 266).background(Ink.base)
    }
}
func copyText(_ text: String) {
    NSPasteboard.general.clearContents()
    NSPasteboard.general.setString(text, forType: .string)
}
struct ChatPicture: View {
    let source: ChatImage
    let label: String
    @LocalState private var preview: CGImage?
    @LocalState private var failed = false
    @LocalState private var enlarged = false
    @LocalState private var detail: CGImage?

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let preview {
                Button {
                    enlarged = true
                } label: {
                    Image(decorative: preview, scale: 1).resizable().scaledToFit()
                        .frame(maxWidth: min(CGFloat(preview.width), 500), maxHeight: min(CGFloat(preview.height), 320))
                        .clipShape(RoundedRectangle(cornerRadius: 7))
                }
                .buttonStyle(.plain).accessibilityLabel(label.isEmpty ? "이미지" : label).help("이미지 크게 보기")
                .sheet(isPresented: $enlarged, onDismiss: { detail = nil }) {
                    VStack(spacing: 12) {
                        HStack {
                            Text(label.isEmpty ? "첨부 이미지" : label).lineLimit(1).truncationMode(.middle)
                            Spacer()
                            Button("닫기") { enlarged = false }.keyboardShortcut(.cancelAction)
                        }
                        Image(decorative: detail ?? preview, scale: 1).resizable().scaledToFit()
                            .frame(width: 820, height: 510)
                    }.padding().background(Ink.base)
                        .task {
                            let result = await load(2048)
                            if !Task.isCancelled { detail = result }
                        }
                }
            } else if failed {
                Label(
                    label.isEmpty ? "이미지를 불러올 수 없습니다" : "이미지를 불러올 수 없습니다 · " + label,
                    systemImage: "exclamationmark.triangle"
                )
                .font(.caption).foregroundStyle(Ink.muted).textSelection(.enabled)
                if case .file(let url) = source {
                    Text(verbatim: url.path).font(.caption).foregroundStyle(Ink.muted).textSelection(.enabled)
                }
            } else {
                ProgressView().controlSize(.small).frame(height: 36)
            }
        }.task(id: source) {
            failed = false
            preview = nil
            let result = await load(1024)
            guard !Task.isCancelled else { return }
            preview = result
            failed = result == nil
        }
    }

    private func load(_ pixels: Int) async -> CGImage? {
        await Task.detached(priority: .userInitiated) { [source] in
            source.thumbnail(maxPixels: pixels)
        }.value
    }
}

struct Bubble: View {
    var user: Bool
    var text: String
    var date: Date?
    let agent: Agent
    var folder = ""
    var images: [ChatImage] = []
    @LocalState private var copied = false
    private var parts: [ChatPart] {
        var message = text
        if user && agent == .codex && !images.isEmpty && text.hasPrefix("# Files mentioned by the user:"),
            text.contains("Image attachment: true"), !text.contains("Image attachment: false"),
            let request = text.range(of: "\n## My request:\n")
        {
            message = String(text[request.upperBound...]).trimmed
        }
        return (user ? ChatPart.split(message, folder: folder) : []) + images.map { .image($0, "첨부 이미지") }
    }
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 7) {
                if user {
                    Image(systemName: "person.fill").font(.system(size: 11)).frame(width: 20, height: 20).background(
                        Ink.border, in: Circle())
                } else {
                    Mark(agent: agent, size: 20)
                }
                Text(user ? "나" : agent.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).fixedSize()
                if let date {
                    ViewThatFits {
                        Text("\(date.dayLabel)  \(date.clock)").fixedSize()
                        Text(date.clock).fixedSize()
                        Color.clear.frame(width: 1, height: 1)
                    }.font(.system(size: 10.5)).foregroundStyle(Ink.muted)
                }
                Spacer()
                Button {
                    copyText(text)
                    copied = true
                    DispatchQueue.main.asyncAfter(deadline: .now() + 1.4) { copied = false }
                } label: {
                    Image(systemName: copied ? "checkmark" : "doc.on.doc").foregroundStyle(
                        copied ? Ink.green : Ink.muted
                    ).font(.system(size: 11))
                }.buttonStyle(.plain).help("메시지 복사")
            }
            if !user && !text.isEmpty { MarkdownMessage(source: text, folder: folder).equatable() }
            let content = parts
            ForEach(content.indices, id: \.self) { i in
                switch content[i] {
                case .text(let body):
                    Text(verbatim: body).font(.system(size: 14)).lineSpacing(5).textSelection(.enabled)
                        .fixedSize(horizontal: false, vertical: true).frame(maxWidth: .infinity, alignment: .leading)
                case .image(let source, let label):
                    ChatPicture(source: source, label: label)
                }
            }
        }.padding(.horizontal, 14).padding(.vertical, 12).background(
            user ? Ink.field : Color.clear, in: RoundedRectangle(cornerRadius: 10))
    }
}
struct Pane: View {
    @EnvironmentObject var store: Store
    let index: Int
    @LocalState private var following = true
    @LocalState private var expanded = 40
    @FocusState private var typing: Bool
    @LocalState private var pasteMonitor: Any?
    var body: some View {
        let id = store.slots[index]
        let session = store.session(id)
        let job = store.conversations[id]
        VStack(spacing: 0) {
            if let agent = session?.agent ?? job?.agent {
                header(agent, session, job)
                Rule()
                transcript(agent, session, job, id)
                composer(agent, job, id)
            } else {
                VStack(spacing: 12) {
                    Image(systemName: "rectangle.on.rectangle").font(.system(size: 25)).foregroundStyle(Ink.muted)
                    Text(store.loading ? "세션을 불러오는 중입니다" : "세션을 선택하세요").font(.headline)
                    if !store.loading {
                        Button("세션 목록 열기") {
                            store.focus = index
                            store.showList = true
                        }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                    }
                }.frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).background(Ink.base)
            .overlay {
                if store.panels > 1 && store.focus == index {
                    Rectangle().strokeBorder(Ink.accent.opacity(0.7), lineWidth: 1).allowsHitTesting(false)
                }
            }
            .contentShape(Rectangle()).simultaneousGesture(TapGesture().onEnded { store.focus = index })
            .onChange(of: typing) { if typing { store.focus = index } }
            .onChange(of: id) {
                following = true
                expanded = 40
            }
    }
    func header(_ a: Agent, _ s: Session?, _ job: Conversation?) -> some View {
        HStack(spacing: 9) {
            Mark(agent: a, size: 24)
            VStack(alignment: .leading, spacing: 4) {
                Text(s?.name ?? "새 세션").lineLimit(1).font(.system(size: 13, weight: .semibold))
                let folder = s?.cwd ?? job?.folder ?? ""
                Text([folder.folderName, s?.model ?? ""].filter { !$0.isEmpty }.joined(separator: "  /  ")).font(
                    .system(size: 11)
                ).lineLimit(1).truncationMode(.middle).foregroundStyle(Ink.muted).help(folder)
            }
            Spacer(minLength: 2)
            if let s, !s.usage.isEmpty {
                VStack(alignment: .trailing, spacing: 4) {
                    Text("\(s.tokens.total.compact) 토큰").font(.system(size: 11, weight: .medium)).monospacedDigit()
                    if let context = s.context { GaugeBar(value: context, height: 4).frame(width: 57) }
                }.help(
                    "세션 누적 입력 \(s.tokens.input.formatted()) · 출력 \(s.tokens.output.formatted())"
                        + (s.context.map { "\n컨텍스트 추정 \(Int(($0*100).rounded()))%" } ?? ""))
            }
        }.padding(.horizontal, 15).frame(height: 57)
    }
    func transcript(_ a: Agent, _ s: Session?, _ job: Conversation?, _ id: String) -> some View {
        let lines = s?.lines ?? []
        let folder = s?.cwd ?? job?.folder ?? ""
        return ScrollViewReader { reader in
            ScrollView {
                LazyVStack(spacing: 9) {
                    if lines.count > expanded {
                        Button("이전 메시지 더 보기") { expanded += 60 }.buttonStyle(.plain).foregroundStyle(Ink.accent)
                    }
                    ForEach(lines.suffix(expanded)) { line in
                        if let activity = line.activity {
                            DisclosureGroup {
                                Text(verbatim: line.text).font(.system(size: 12, design: .monospaced)).textSelection(
                                    .enabled
                                )
                                .frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                            } label: {
                                HStack(spacing: 7) {
                                    Mark(agent: a, size: 18)
                                    Text(a.title + " · " + activity).lineLimit(1)
                                    Spacer()
                                    Text(line.date.clock).font(.caption)
                                }.font(.system(size: 12, weight: .medium)).foregroundStyle(Ink.muted)
                            }.padding(12).background(Ink.side, in: RoundedRectangle(cornerRadius: 8))
                        } else {
                            Bubble(
                                user: line.user, text: line.text, date: line.date, agent: a, folder: folder,
                                images: line.images)
                        }
                    }
                    if let job {
                        ForEach(job.queued) { item in
                            VStack(alignment: .leading, spacing: 3) {
                                Bubble(
                                    user: true, text: item.text, date: item.date, agent: a, folder: folder,
                                    images: item.attachments.map { .bytes($0.data) })
                                Label("Codex 대기열 등록됨 · 처리 대기", systemImage: "clock").font(.caption).foregroundStyle(
                                    Ink.accent
                                ).padding(.leading, 12)
                            }
                        }
                        if !job.sent.isEmpty
                            && !lines.suffix(10).contains(where: {
                                $0.user && $0.text == job.sent.trimmed && $0.images.count == job.sentImages.count
                            })
                        {
                            Bubble(
                                user: true, text: job.sent, date: nil, agent: a, folder: folder,
                                images: job.sentImages.map { .bytes($0.data) })
                        }
                        if !job.reply.isEmpty && lines.last?.text != job.reply.trimmed {
                            Bubble(user: false, text: job.reply, date: nil, agent: a, folder: folder)
                        }
                        if job.running {
                            HStack {
                                ProgressView().controlSize(.small)
                                Text("\(a.title) 응답 중…")
                                Spacer()
                            }.foregroundStyle(Ink.muted).padding(12)
                        }
                        if !job.error.isEmpty {
                            Text(job.error).foregroundStyle(Ink.warm).textSelection(.enabled).padding(10)
                        }
                    }
                    if lines.isEmpty && job?.sent.isEmpty != false && job?.error.isEmpty != false {
                        Text(s == nil ? "\(a.title)에서 새 대화를 시작하세요." : "표시할 대화 내용이 없습니다.").foregroundStyle(Ink.muted)
                            .padding(.top, 32)
                    }
                    Color.clear.frame(height: 1).id("end")
                        .onAppear { following = true }.onDisappear { following = false }
                }.padding(.horizontal, 16).padding(.vertical, 12).frame(maxWidth: 820).frame(maxWidth: .infinity)
            }.defaultScrollAnchor(.bottom).id(id)
                .onChange(of: lines.last?.id) { if following { reader.scrollTo("end", anchor: .bottom) } }
                .onChange(of: job?.running) { reader.scrollTo("end", anchor: .bottom) }
                .overlay(alignment: .bottomTrailing) {
                    if !following {
                        SmallButton(icon: "arrow.down.circle.fill", hint: "마지막 메시지") {
                            reader.scrollTo("end", anchor: .bottom)
                        }.background(Ink.field, in: Circle()).padding()
                    }
                }
        }
    }
    func composer(_ a: Agent, _ job: Conversation?, _ id: String) -> some View {
        VStack(alignment: .leading, spacing: 9) {
            if let job, !job.attachments.isEmpty {
                ScrollView(.horizontal) {
                    HStack(spacing: 8) {
                        ForEach(job.attachments) { attachment in
                            Image(decorative: attachment.preview, scale: 1).resizable().scaledToFit()
                                .frame(width: 80, height: 58).background(
                                    Ink.base, in: RoundedRectangle(cornerRadius: 6)
                                )
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .overlay(alignment: .topTrailing) {
                                    Button {
                                        store.conversations[id]?.attachments.removeAll { $0.id == attachment.id }
                                    } label: {
                                        Image(systemName: "xmark.circle.fill").font(.system(size: 16))
                                            .symbolRenderingMode(.palette).foregroundStyle(.white, .black.opacity(0.75))
                                    }.buttonStyle(.plain).padding(3).help("첨부 삭제").accessibilityLabel("첨부 삭제")
                                }
                        }
                    }
                }.scrollIndicators(.hidden).frame(height: 58)
            }
            TextField(
                "\(a.title)에 메시지 보내기",
                text: Binding(get: { store.conversations[id]?.prompt ?? "" }, set: { store.edit(id, text: $0) }),
                axis: .vertical
            )
            .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...5).focused($typing)
            .onChange(of: typing) { updatePasteMonitor(typing) }
            .onDisappear { updatePasteMonitor(false) }
            .onKeyPress(.return, phases: .down) { press in
                guard press.modifiers == .command else { return .ignored }
                store.send(id)
                return .handled
            }
            HStack(spacing: 6) {
                SmallButton(icon: "photo.badge.plus", hint: "클립보드 이미지 붙여넣기 ⌘V") {
                    if !store.pasteImages(id) { store.alert = "클립보드에 이미지가 없습니다." }
                    typing = true
                }
                Text(a.title).font(.system(size: 11, weight: .medium)).foregroundStyle(Ink.muted)
                Spacer()
                if job?.running == true {
                    Button("중지") { store.stop(id) }.controlSize(.small)
                } else {
                    Text("⌘↩").font(.system(size: 11)).foregroundStyle(Ink.muted)
                    Button {
                        store.send(id)
                    } label: {
                        Image(systemName: "arrow.up").font(.system(size: 13, weight: .bold)).foregroundStyle(Ink.base)
                            .frame(width: 28, height: 25).background(
                                job?.hasDraft == true ? Ink.accent : Ink.muted,
                                in: RoundedRectangle(cornerRadius: 7))
                    }.buttonStyle(.plain).disabled(job?.hasDraft != true).help("보내기 ⌘↩")
                }
            }
        }.padding(12).background(Ink.field, in: RoundedRectangle(cornerRadius: 11))
            .overlay(RoundedRectangle(cornerRadius: 11).stroke(typing ? Ink.accent : Ink.border))
            .padding(.horizontal, 15).padding(.bottom, 14).padding(.top, 4)
    }

    // 입력창이 활성화된 동안만 이미지 붙여넣기를 처리한다.
    private func updatePasteMonitor(_ active: Bool) {
        if let pasteMonitor { NSEvent.removeMonitor(pasteMonitor) }
        pasteMonitor = nil
        guard active else { return }
        pasteMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            guard event.keyCode == 9,
                event.modifierFlags.intersection([.command, .shift, .option, .control]) == .command,
                event.window?.isKeyWindow == true, event.window?.attachedSheet == nil, NSApp.modalWindow == nil,
                typing, store.focus == index, store.pasteImages(store.slots[index])
            else { return event }
            return nil
        }
    }
}
