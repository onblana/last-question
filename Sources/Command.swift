import Foundation

struct StreamEvent {
    var uid = ""
    var answer = ""
    var error = ""
    var limits = Limits()
    var started = false
    var busy = false
    var queued: PendingInput?
    mutating func consume(_ a: JSON, _ agent: Agent) {
        let kind = a.str("type")
        if kind == "error" {
            error =
                [a.str("message"), a.obj("error").str("message"), a.obj("error").obj("data").str("message")].first(
                    where: { !$0.isEmpty }) ?? "CLI 오류"
        }
        switch agent {
        case .codex:
            if kind == "turn.started" || kind == "thread.started" { started = true }
            if kind == "thread.started" { uid = a.str("thread_id") }
            let item = a.obj("item")
            if kind == "item.completed" && item.str("type") == "agent_message" { answer = item.str("text") }
            if kind == "turn.failed" { error = a.obj("error").str("message") }
            if kind == "turn.completed" { error = "" }
        case .claude:
            if !a.str("session_id").isEmpty { uid = a.str("session_id") }
            if kind == "result" {
                if a["is_error"] as? Bool == true { error = a.str("result") } else { answer = a.str("result") }
            }
            if kind == "rate_limit_event" { limits.merge(Transcript.claudeLimit(a, date: Date())) }
        case .opencode:
            if !a.str("sessionID").isEmpty { uid = a.str("sessionID") }
            if kind == "text" { answer += a.obj("part").str("text") }
        }
    }
}
struct Command {
    let agent: Agent
    let uid: String?
    let folder: String
    let prompt: String
    var fork = false
    var attachments: [Attachment] = []
    private let staging = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    var args: [String] {
        let files = attachments.map { staging.appendingPathComponent($0.filename).path }
        switch agent {
        case .codex:
            let base =
                ["exec", "--json", "--skip-git-repo-check"] + (uid.map { [fork ? "fork" : "resume", $0] } ?? [])
            return base + files.map { "--image=" + $0 } + (files.isEmpty ? ["-"] : ["--", "-"])
        case .claude:
            return ["-p", "--output-format", "stream-json", "--verbose"] + (uid.map { ["--resume", $0] } ?? [])
                + (attachments.isEmpty ? [] : ["--input-format", "stream-json"])
        case .opencode:
            return ["run", "--format", "json"] + (uid.map { ["--session", $0] } ?? [])
                + files.flatMap { ["--file", $0] }
        }
    }
    private func standardInput() throws -> Data {
        guard agent == .claude, !attachments.isEmpty else { return Data((prompt + "\n").utf8) }
        var content: [JSON] = attachments.map {
            [
                "type": "image",
                "source": ["type": "base64", "media_type": $0.mime, "data": $0.data.base64EncodedString()],
            ]
        }
        content.append(["type": "text", "text": prompt])
        let message: JSON = ["type": "user", "message": ["role": "user", "content": content] as JSON]
        var input = try JSONSerialization.data(withJSONObject: message, options: .withoutEscapingSlashes)
        input.append(10)
        return input
    }
    var validID: Bool {
        guard let uid else { return true }
        if agent == .opencode { return uid.range(of: "^ses_[a-zA-Z0-9_-]+$", options: .regularExpression) != nil }
        return UUID(uuidString: uid) != nil
    }
    func run(
        executable: String, process: Process, onLimits: @escaping (Limits) -> Void = { _ in },
        complete: @escaping (StreamEvent) -> Void
    ) throws {
        guard validID else {
            throw NSError(domain: "Last Question", code: 1, userInfo: [NSLocalizedDescriptionKey: "올바른 세션 ID가 아닙니다."])
        }
        let input = Pipe()
        let output = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = args
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = (Agent.search + [env["PATH"] ?? "/usr/bin:/bin"]).joined(separator: ":")
        process.environment = env
        process.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        let payload = try standardInput()
        // 큰 이미지를 쓰는 중 CLI가 먼저 종료되어도 앱은 계속 실행한다.
        _ = fcntl(input.fileHandleForWriting.fileDescriptor, F_SETNOSIGPIPE, 1)
        let needsFiles = agent != .claude && !attachments.isEmpty
        if needsFiles {
            try FileManager.default.createDirectory(
                at: staging, withIntermediateDirectories: false,
                attributes: [.posixPermissions: 0o700])
        }
        do {
            if needsFiles {
                for image in attachments {
                    try image.data.write(to: staging.appendingPathComponent(image.filename))
                }
            }
            try process.run()
        } catch {
            if needsFiles { try? FileManager.default.removeItem(at: staging) }
            throw error
        }
        // 셸을 거치지 않고 사용자 메시지를 표준 입력으로만 전달한다.
        DispatchQueue.global().async {
            try? input.fileHandleForWriting.write(contentsOf: payload)
            try? input.fileHandleForWriting.close()
        }
        DispatchQueue.global().async {
            var event = StreamEvent()
            var pending = Data()
            var tail = ""
            func consume(_ bytes: Data) {
                if let json = try? JSONSerialization.jsonObject(with: bytes) as? JSON {
                    let previous = event.limits
                    event.consume(json, self.agent)
                    if previous != event.limits {
                        let latest = event.limits
                        DispatchQueue.main.async { onLimits(latest) }
                    }
                } else {
                    tail = String((tail + String(decoding: bytes, as: UTF8.self) + "\n").suffix(800))
                }
            }
            while true {
                let data = output.fileHandleForReading.availableData
                if data.isEmpty { break }
                pending.append(data)
                while let i = pending.firstIndex(of: 10) {
                    consume(pending[..<i])
                    pending.removeSubrange(...i)
                }
            }
            if !pending.isEmpty { consume(pending) }
            process.waitUntilExit()
            if needsFiles { try? FileManager.default.removeItem(at: self.staging) }
            if process.terminationStatus != 0 && event.error.isEmpty {
                event.error =
                    process.terminationReason == .uncaughtSignal && process.terminationStatus == 9
                    ? "macOS가 CLI를 종료했습니다. 설치 상태와 코드 서명을 확인하세요."
                    : tail.trimmed.isEmpty ? "CLI 종료 코드 \(process.terminationStatus)" : tail.trimmed
            }
            if event.answer.isEmpty && event.uid.isEmpty && event.error.isEmpty {
                event.error = "CLI 응답을 읽지 못했습니다. 실행 파일과 로그인 상태를 확인하세요."
            }
            event.busy =
                process.terminationReason == .exit && process.terminationStatus != 0 && self.isWriterConflict(event)
            let result = event
            DispatchQueue.main.async { complete(result) }
        }
    }
}

struct PendingInput: Identifiable {
    let id: String
    let date: Date
    let text: String
    var attachments: [Attachment] = []
    func recorded(in lines: [Line]) -> Bool {
        lines.contains {
            $0.user && ($0.clientID == id || ($0.clientID == nil && $0.date >= date && $0.text == text.trimmed))
        }
    }
}

extension Command {
    func isWriterConflict(_ event: StreamEvent) -> Bool {
        guard agent == .codex, let uid, validID, !fork, !event.started, event.uid.isEmpty, event.answer.isEmpty else {
            return false
        }
        return event.error.lowercased().contains("thread \(uid.lowercased()) already has an active writer")
    }

    // 사용자가 대기를 선택한 경우에만 원래 대화의 대기열에 한 번 등록한다.
    func enqueueIfBusy(
        _ event: StreamEvent, executable: String, environment: [String: String], server: Process = Process()
    ) -> StreamEvent {
        guard isWriterConflict(event), let uid else { return event }

        let item = PendingInput(
            id: UUID().uuidString.lowercased(), date: Date(), text: prompt, attachments: attachments)
        server.executableURL = URL(fileURLWithPath: executable)
        server.currentDirectoryURL = URL(fileURLWithPath: folder, isDirectory: true)
        server.arguments = ["app-server", "--stdio"]
        server.environment = environment
        let input = Pipe()
        let output = Pipe()
        server.standardInput = input
        server.standardOutput = output
        server.standardError = FileHandle.nullDevice
        let writer = input.fileHandleForWriting
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        var requested = false
        defer {
            try? writer.close()
            if server.isRunning { server.terminate() }
        }
        func send(_ message: JSON) throws {
            var data = try JSONSerialization.data(withJSONObject: message)
            data.append(10)
            try writer.write(contentsOf: data)
        }
        do {
            try server.run()
            DispatchQueue.global().asyncAfter(deadline: .now() + 15) {
                if server.isRunning { server.terminate() }
            }
            let info: JSON = ["name": "agent_desk", "title": "Last Question", "version": "1.0"]
            try send([
                "id": 1, "method": "initialize",
                "params": ["clientInfo": info, "capabilities": ["experimentalApi": true]] as JSON,
            ])
            var pending = Data()
            while true {
                let bytes = output.fileHandleForReading.availableData
                if bytes.isEmpty { break }
                pending.append(bytes)
                while let i = pending.firstIndex(of: 10) {
                    let line = pending[..<i]
                    pending.removeSubrange(...i)
                    guard let value = try? JSONSerialization.jsonObject(with: line) as? JSON else { continue }
                    if value.num("id") == 1 && !requested && value["result"] != nil {
                        try send(["method": "initialized", "params": JSON()])
                        // 대기열에서 나중에 실행해도 임시 파일에 의존하지 않는다.
                        var content = attachments.map {
                            ["type": "image", "url": "data:" + $0.mime + ";base64," + $0.data.base64EncodedString()]
                        }
                        content.append(["type": "text", "text": prompt])
                        let params: JSON = [
                            "threadId": uid, "clientUserMessageId": item.id,
                            "input": content,
                        ]
                        try send(["id": 2, "method": "thread/queue/add", "params": params])
                        requested = true
                    } else if value.num("id") == 2 && requested {
                        let queued = value.obj("result").obj("queuedSubmission")
                        if !queued.str("id").isEmpty && queued.str("clientUserMessageId") == item.id {
                            return StreamEvent(uid: uid, queued: item)
                        }
                        if let error = value["error"] as? JSON {
                            return StreamEvent(error: "Codex 대기열 등록 실패 · " + error.str("message"))
                        }
                        break
                    } else if value.num("id") == 1 && value["error"] != nil {
                        break
                    }
                }
            }
        } catch {
            if !requested { return StreamEvent(error: "Codex 대기열에 연결할 수 없습니다. " + error.localizedDescription) }
        }
        return StreamEvent(
            error: requested
                ? "등록 여부를 확인할 수 없습니다. 중복 전송을 피하려면 Codex 대기열을 먼저 확인하세요."
                : "다른 창에서 대화를 사용 중이며 대기열에 연결하지 못했습니다. Codex에서 해당 대화를 확인하세요.")
    }
}
