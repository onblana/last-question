import SwiftUI

struct Conversation {
    var agent: Agent
    var folder: String
    var uid: String?
    var parentUID: String?
    var villageID: String?
    var prompt = ""
    var attachments: [Attachment] = []
    var hasDraft: Bool { !prompt.trimmed.isEmpty || !attachments.isEmpty }
    var sent = ""
    var sentImages: [Attachment] = []
    var queued: [PendingInput] = []
    var reply = ""
    var error = ""
    var process: Process?
    var stopped = false
    var running: Bool { process != nil }
}

@MainActor final class Store: ObservableObject {
    @Published var snapshot = Snapshot()
    @Published var stats = Stats(Snapshot(), agent: nil, count: 30)
    @Published var agent: Agent? { didSet { compute() } }
    @Published var days = 30 { didSet { compute() } }
    @Published var query = ""
    @Published var slots = ["", "", "", ""]
    @Published var focus = 0
    @Published var panels = 1
    @Published var showList = true
    @Published var conversations = [String: Conversation]()
    @Published var loading = true
    @Published var checking = false
    @Published var checked: Date?
    @Published var live = Limits()
    @Published var usageStatus = ""
    private var usageStarted = Date.distantPast
    private var queryingUsage = false
    private var retryDelay: TimeInterval = 60
    @Published var connections = false
    @Published var alert = ""
    @Published var limitAgent = Agent.codex
    @Published var searchFocus = false
    private var trusted = Set<String>()
    private var timer: Timer?
    private var day = Calendar.current.startOfDay(for: Date())
    private let library = Library()
    private let queue = DispatchQueue(label: "last-question.library", qos: .userInitiated)
    private var pending = false
    var list: [Session] {
        snapshot.sessions.filter { s in
            !s.subagent && (agent == nil || s.agent == agent)
                && (query.trimmed.isEmpty || s.name.localizedCaseInsensitiveContains(query.trimmed)
                    || s.cwd.localizedCaseInsensitiveContains(query.trimmed)
                    || s.model.localizedCaseInsensitiveContains(query.trimmed))
        }
    }
    var quota: Limits {
        var result = snapshot.limits[limitAgent] ?? Limits()
        if limitAgent == .claude { result.merge(live) }
        return result
    }
    func compute() { stats = Stats(snapshot, agent: agent, count: days) }
    func session(_ key: String) -> Session? { snapshot.sessions.first { $0.id == key } }
    func begin() {
        guard timer == nil else { return }
        refresh(force: true)
        timer = Timer.scheduledTimer(withTimeInterval: 5, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refresh() }
        }
    }
    private func apply(_ value: Snapshot) {
        snapshot = value
        compute()
        if slots[0].isEmpty { slots[0] = list.first?.id ?? "" }
        for (id, job) in conversations where !job.queued.isEmpty {
            if let latest = session(id) {
                conversations[id]?.queued.removeAll { $0.recorded(in: latest.lines) }
            }
        }
        let finished = conversations.filter { !$0.value.running && $0.value.error.isEmpty && $0.value.uid != nil }
        for (id, job) in finished {
            if let latest = session(id), latest.lines.last?.user == false, !job.reply.isEmpty,
                latest.lines.suffix(4).contains(where: { $0.text == job.reply.trimmed })
            {
                conversations[id]?.reply = ""
                conversations[id]?.sent = ""
                conversations[id]?.sentImages = []
            }
        }
    }
    private func refreshUsage(force: Bool) {
        guard !queryingUsage, Agent.claude.path != nil else { return }
        let elapsed = Date().timeIntervalSince(usageStarted)
        guard elapsed >= (force ? 10 : retryDelay) else { return }
        queryingUsage = true
        usageStarted = Date()
        if live == Limits() { usageStatus = "Claude Code 한도 조회 중…" }
        DispatchQueue.global(qos: .utility).async {
            let result = ClaudeUsage.read()
            DispatchQueue.main.async {
                self.queryingUsage = false
                if let result {
                    if result == Limits() {
                        self.live = Limits()
                        self.usageStatus = "계정에서 한도를 제공하지 않습니다."
                    } else {
                        self.live.merge(result)
                        self.usageStatus = ""
                    }
                    self.retryDelay = 60
                } else {
                    self.retryDelay = min(300, self.retryDelay * 2)
                    self.usageStatus = self.live == Limits() ? "조회 실패 · CLI 로그인 상태 확인" : "조회 실패 · 마지막 확인값 표시 중"
                }
            }
        }
    }
    func refresh(force: Bool = false) {
        refreshUsage(force: force)
        if checking {
            pending = pending || force
            return
        }
        checking = true
        let library = library
        queue.async {
            let result = library.scan(force: force) { snapshot in
                DispatchQueue.main.async { self.apply(snapshot) }
            }
            DispatchQueue.main.async {
                self.loading = false
                self.checking = false
                self.checked = Date()
                if let result { self.apply(result) }
                if !Calendar.current.isDateInToday(self.day) {
                    self.day = Date()
                    self.compute()
                }
                if self.pending {
                    self.pending = false
                    self.refresh(force: true)
                }
            }
        }
    }
    func filter(_ a: Agent?) {
        agent = a
        query = ""
        showList = true
        limitAgent = a ?? .codex
        if panels == 1 && conversations[slots[0]]?.running != true && conversations[slots[0]]?.hasDraft != true {
            slots[0] = list.first?.id ?? ""
        }
    }
    func layout(_ n: Int) {
        if focus >= n {
            slots.swapAt(0, focus)
            focus = 0
        }
        panels = n
        for i in 0..<n where slots[i].isEmpty {
            slots[i] = list.first { !slots.contains($0.id) }?.id ?? ""
        }
    }
    func select(_ id: String) {
        if let i = slots.firstIndex(of: id) {
            if i < panels {
                focus = i
                return
            }
            slots[i] = ""
        }
        slots[focus] = id
    }
    func newChat(_ a: Agent) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "여기서 시작"
        panel.message = "\(a.title)에서 사용할 신뢰할 수 있는 작업 폴더를 선택하세요."
        if let s = session(slots[focus]) { panel.directoryURL = URL(fileURLWithPath: s.cwd) }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let id = "new-" + UUID().uuidString
        conversations[id] = Conversation(agent: a, folder: url.path)
        select(id)
    }
    private func prepare(_ id: String) {
        if conversations[id] == nil, let s = session(id) {
            conversations[id] = Conversation(agent: s.agent, folder: s.cwd, uid: s.uid)
        }
    }
    func edit(_ id: String, text: String) {
        prepare(id)
        conversations[id]?.prompt = text
    }
    @discardableResult
    func pasteImages(_ id: String, from board: NSPasteboard = .general) -> Bool {
        guard let images = Attachment.read(board) else { return false }
        guard !images.isEmpty else {
            alert = "이미지를 읽을 수 없습니다. 다른 이미지로 다시 시도하세요."
            return true
        }
        prepare(id)
        conversations[id]?.attachments.append(contentsOf: images)
        return true
    }
    func stop(_ id: String) {
        guard let p = conversations[id]?.process, p.isRunning else { return }
        conversations[id]?.stopped = true
        p.terminate()
    }
    func send(_ id: String) {
        guard var job = conversations[id], !job.running, job.hasDraft else { return }
        guard let path = job.agent.path else {
            alert = "\(job.agent.title) CLI를 찾지 못했습니다."
            return
        }
        var directory: ObjCBool = false
        guard job.folder.hasPrefix("/"), FileManager.default.fileExists(atPath: job.folder, isDirectory: &directory),
            directory.boolValue
        else {
            alert = "원래 작업 폴더를 찾지 못했습니다. 새 세션에서 폴더를 선택하세요."
            return
        }
        let trust = job.agent.rawValue + ":" + job.folder
        if !trusted.contains(trust) {
            let dialog = NSAlert()
            dialog.messageText = "\(job.agent.title)에 메시지를 보낼까요?"
            dialog.informativeText =
                "\(job.folder)\n\nCLI는 이 폴더의 설정과 권한을 사용합니다. 파일을 읽거나 변경할 수 있으며 계정 사용량이 발생합니다. \(job.agent == .codex ? "다른 창에서 사용 중이면 전송 방법을 선택할 수 있습니다." : "이미 실행 중인 세션에서는 동시에 입력하지 마세요.")"
            dialog.addButton(withTitle: "보내기")
            dialog.addButton(withTitle: "취소")
            guard dialog.runModal() == .alertFirstButtonReturn else { return }
            trusted.insert(trust)
        }
        let prompt = job.prompt.trimmed.isEmpty ? "첨부한 이미지를 확인해 주세요." : job.prompt
        let request = Command(
            agent: job.agent, uid: job.uid, folder: job.folder, prompt: prompt, attachments: job.attachments)
        let p = Process()
        do {
            try request.run(
                executable: path, process: p,
                onLimits: { [weak self] incoming in
                    self?.live.merge(incoming)
                    self?.usageStatus = ""
                },
                complete: { [weak self] result in
                    if result.busy && self?.conversations[id]?.stopped == false {
                        self?.chooseDelivery(id, request: request, executable: path, event: result)
                    } else {
                        self?.finish(id, result: result)
                    }
                })
            job.process = p
            job.sent = prompt
            job.sentImages = job.attachments
            job.attachments = []
            job.prompt = ""
            job.reply = ""
            job.error = ""
            job.stopped = false
            conversations[id] = job
        } catch { alert = error.localizedDescription }
    }
    private func chooseDelivery(_ id: String, request: Command, executable: String, event: StreamEvent) {
        let dialog = NSAlert()
        dialog.messageText = "다른 Codex 창에서 이 대화를 사용 중입니다."
        dialog.informativeText =
            "기존 대화에서 기다리려면 대기열을 선택하세요. 원래 창에서 처리를 시작해야 답변이 옵니다. 복사본을 선택하면 이전 대화 내용을 이어받은 새 세션으로 보냅니다. 두 세션은 같은 작업 폴더를 사용합니다."
        dialog.addButton(withTitle: "기존 대화 대기열에 넣기")
        dialog.addButton(withTitle: "복사본에서 바로 보내기")
        dialog.addButton(withTitle: "취소").keyEquivalent = "\u{1b}"
        let choice = dialog.runModal()
        let process = Process()
        conversations[id]?.process = process
        switch choice {
        case .alertFirstButtonReturn:
            let environment = ProcessInfo.processInfo.environment
            DispatchQueue.global(qos: .userInitiated).async {
                let result = request.enqueueIfBusy(
                    event, executable: executable, environment: environment, server: process)
                DispatchQueue.main.async { self.finish(id, result: result) }
            }
        case .alertSecondButtonReturn:
            var copy = request
            copy.fork = true
            do {
                try copy.run(executable: executable, process: process) { [weak self] result in
                    self?.finish(id, result: result, forked: true)
                }
            } catch { finish(id, result: StreamEvent(error: error.localizedDescription)) }
        default:
            finish(id, result: StreamEvent(error: "전송을 취소했습니다."))
        }
    }
    private func finish(_ id: String, result: StreamEvent, forked: Bool = false) {
        guard var job = conversations.removeValue(forKey: id) else { return }
        if forked, !result.uid.isEmpty, result.uid != job.uid {
            var original = job
            original.process = nil
            original.sent = ""
            original.sentImages = []
            conversations[id] = original
            job.villageID = nil
            job.parentUID = job.uid
            job.uid = result.uid
            job.queued = []
            job.prompt = ""
            job.attachments = []
        }
        job.process = nil
        job.error = job.stopped ? "작업을 중지했습니다." : result.error
        job.reply = result.answer
        if let item = result.queued {
            job.queued.append(item)
            job.sent = ""
            job.sentImages = []
        }
        live.merge(result.limits)
        if job.uid == nil && !result.uid.isEmpty {
            // 새 대화에 CLI 세션 ID가 생겨도 주민의 이동 위치는 유지한다.
            job.villageID = id
            job.uid = result.uid
        }
        let key = job.uid.map { job.agent.rawValue + ":" + $0 } ?? id
        if !job.error.isEmpty && !job.hasDraft {
            job.prompt = job.sent
            job.attachments = job.sentImages
            job.sent = ""
            job.sentImages = []
        }
        conversations[key] = job
        for i in slots.indices where slots[i] == id { slots[i] = key }
        refresh(force: true)
    }
}
