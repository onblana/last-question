import Foundation

struct Transcript {
    private let iso = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    private let seconds = Date.ISO8601FormatStyle()
    func read(_ data: Data, agent: Agent, file: URL, fallback: Date) -> Session? {
        var s = Session(agent: agent, uid: file.deletingPathExtension().lastPathComponent)
        var recorded = [Use]()
        var legacy = [Use]()
        var backup = [Line]()
        var indices = [String: Int]()
        var lastTotal = -1
        var isCodex = false
        let child = file.path.contains("/subagents/")
        if agent == .claude && child {
            s.subagent = true
            s.parentUID = file.deletingLastPathComponent().deletingLastPathComponent().lastPathComponent
        }
        var custom = ""
        var automatic = ""
        var previous = Tokens()
        let prefix = file.lastPathComponent
        // 큰 도구 결과는 JSON으로 변환하기 전에 제외한다.
        data.withUnsafeBytes { (buffer: UnsafeRawBufferPointer) in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let start = base.advanced(by: offset)
                let lineStart = offset
                let size =
                    memchr(start, 10, buffer.count - offset).map { start.distance(to: $0) } ?? (buffer.count - offset)
                offset += size + 1
                guard size > 2 else { continue }
                let head = String(decoding: UnsafeRawBufferPointer(start: start, count: min(size, 240)), as: UTF8.self)
                if agent == .codex {
                    if ![
                        "session_meta", "turn_context", "token_usage_record", "token_count", "item_completed",
                        "task_started", "task_complete", "turn_aborted",
                        "user_message", "agent_message", "\"type\":\"message\"",
                    ].contains(where: head.contains) {
                        continue
                    }
                    if head.contains("item_completed") && !head.contains("Message") && !head.contains("message")
                        && size > 15000
                    {
                        continue
                    }
                } else if head.hasPrefix("{\"type\"")
                    && !["\"assistant\"", "\"user\"", "custom-title", "ai-title", "rate_limit_event"].contains(
                        where: head.contains)
                {
                    continue
                }
                autoreleasepool {
                    guard let a = try? JSONSerialization.jsonObject(with: Data(bytes: start, count: size)) as? JSON
                    else { return }
                    let kind = a.str("type")
                    let time = a.str("timestamp")
                    let date = (try? iso.parse(time)) ?? (try? seconds.parse(time)) ?? fallback
                    let key = prefix + "#\(offset)"
                    func images(_ message: JSON) -> [ChatImage] {
                        ChatImage.attachments(message, file: file, range: lineStart..<(lineStart + size))
                    }
                    if agent == .codex {
                        let p = a.obj("payload")
                        switch kind {
                        case "session_meta":
                            // 분기 로그 안에 복사된 상위 세션의 메타데이터가 뒤따를 수 있다.
                            guard !isCodex, !p.str("id").isEmpty else { return }
                            isCodex = true
                            s.uid = p.str("id")
                            s.cwd = p.str("cwd")
                            let spawn = p.obj("source").obj("subagent").obj("thread_spawn")
                            s.parentUID = [
                                p.str("parent_thread_id"), spawn.str("parent_thread_id"), p.str("forked_from_id"),
                            ]
                            .first { !$0.isEmpty && $0 != s.uid }
                            s.subagent =
                                p.obj("source")["subagent"] != nil || p.str("source").contains("subagent")
                                || p.str("thread_source").contains("subagent")
                        case "turn_context":
                            if !p.str("model").isEmpty { s.model = p.str("model") }
                            if !p.str("cwd").isEmpty { s.cwd = p.str("cwd") }
                        case "token_usage_record":
                            let u = p.obj("usage")
                            if !p.str("model").isEmpty { s.model = p.str("model") }
                            let v = Tokens(input: u.num("input_tokens"), output: u.num("output_tokens"))
                            if v.total > 0 {
                                recorded.append(Use(date: date, model: s.model, value: v, key: p.str("response_id")))
                            }
                        case "event_msg":
                            switch p.str("type") {
                            case "task_started": s.activity = .working
                            case "task_complete": s.activity = .done
                            case "turn_aborted": s.activity = .stopped
                            case "item_completed":
                                let item = p.obj("item")
                                let type = item.str("type")
                                if ["UserMessage", "AgentMessage", "userMessage", "agentMessage"].contains(type) {
                                    let content = item.texts("content")
                                    let text = content.isEmpty ? item.str("text") : content
                                    let user = type.lowercased() == "usermessage"
                                    var attachments = images(item)
                                    // 임시 파일이 사라져도 같은 메시지에 저장된 이미지로 표시한다.
                                    if user, let original = backup.last, original.user, !original.images.isEmpty,
                                        original.images.count == attachments.count, original.text == text.trimmed
                                    {
                                        attachments = original.images
                                    }
                                    s.append(
                                        text, user: user, date: date, key: item.str("id"),
                                        clientID: item["client_id"] as? String, images: attachments)
                                }
                            case "user_message", "agent_message":
                                let text = p.str("message")
                                let user = p.str("type") == "user_message"
                                var attachments = [ChatImage]()
                                if user, let original = backup.last, original.user, original.text == text.trimmed,
                                    !original.images.isEmpty
                                {
                                    attachments = original.images
                                } else if user, let paths = p["local_images"] as? [String] {
                                    attachments = paths.filter { $0.hasPrefix("/") }.map {
                                        .file(URL(fileURLWithPath: $0))
                                    }
                                }
                                s.append(text, user: user, date: date, key: key, images: attachments)
                            case "token_count":
                                let limits = p.obj("rate_limits")
                                if ["codex", ""].contains(limits.str("limit_id")) {
                                    for name in ["primary", "secondary"] {
                                        let r = limits.obj(name)
                                        s.limits.add(
                                            r.num("window_minutes"), r["used_percent"], r.num("resets_at"), date)
                                    }
                                }
                                let info = p.obj("info")
                                let total = info.obj("total_token_usage")
                                let last = info.obj("last_token_usage")
                                let window = info.num("model_context_window")
                                if window > 0 && last.num("total_tokens") > 0 {
                                    s.context = Double(last.num("total_tokens")) / Double(window)
                                }
                                let sum = Tokens(input: total.num("input_tokens"), output: total.num("output_tokens"))
                                guard sum.total > 0, sum.total != lastTotal else { return }
                                // 분기된 대화가 물려받은 누적 토큰을 다시 더하지 않는다.
                                var v = Tokens(input: last.num("input_tokens"), output: last.num("output_tokens"))
                                if v.total == 0 {
                                    v = Tokens(
                                        input: max(0, sum.input - previous.input),
                                        output: max(0, sum.output - previous.output))
                                }
                                previous = sum
                                lastTotal = sum.total
                                if v.total > 0 {
                                    legacy.append(
                                        Use(date: date, model: s.model, value: v, key: s.uid + "#\(sum.total)"))
                                }
                            default: return
                            }
                        case "response_item":
                            let role = p.str("role")
                            if p.str("type") == "message" && ["user", "assistant"].contains(role) {
                                var t = p.texts("content").trimmed
                                let attachments = images(p)
                                if !attachments.isEmpty, let blocks = p["content"] as? [JSON] {
                                    t =
                                        blocks.filter {
                                            !$0.str("text").hasPrefix("<image name=") && $0.str("text") != "</image>"
                                        }.map { $0.str("text") }.joined(separator: "\n").trimmed
                                }
                                if (!t.isEmpty || !attachments.isEmpty) && !t.hasPrefix("<environment_context>")
                                    && !t.hasPrefix("# AGENTS.md")
                                {
                                    backup.append(
                                        Line(id: key, date: date, user: role == "user", text: t, images: attachments))
                                }
                            }
                            return
                        default: return
                        }
                    } else {
                        if kind == "custom-title" {
                            custom = a.str("customTitle")
                            return
                        }
                        if kind == "ai-title" {
                            automatic = a.str("aiTitle")
                            return
                        }
                        if kind == "rate_limit_event" {
                            s.limits.merge(Self.claudeLimit(a, date: date))
                            return
                        }
                        guard ["user", "assistant"].contains(kind) else { return }
                        if !child && !a.str("sessionId").isEmpty { s.uid = a.str("sessionId") }
                        if !a.str("cwd").isEmpty { s.cwd = a.str("cwd") }
                        let message = a.obj("message")
                        if !child, let parent = a["parentSessionId"] as? String, !parent.isEmpty, parent != s.uid {
                            s.parentUID = parent
                        }
                        let blocks = message["content"] as? [JSON] ?? []
                        if a["isApiErrorMessage"] as? Bool == true {
                            s.activity = .error
                        } else if kind == "assistant" {
                            s.activity =
                                message.str("stop_reason") == "tool_use"
                                    || blocks.contains { $0.str("type") == "tool_use" } ? .working : .done
                        } else if blocks.contains(where: { $0.str("type") == "tool_result" }) {
                            s.activity = .working
                        }
                        if kind == "assistant" && message.str("model") != "<synthetic>" {
                            let u = message.obj("usage")
                            if !message.str("model").isEmpty { s.model = message.str("model") }
                            let v = Tokens(
                                input: u.num("input_tokens") + u.num("cache_creation_input_tokens")
                                    + u.num("cache_read_input_tokens"), output: u.num("output_tokens"))
                            let id = message.str("id").isEmpty ? key : message.str("id")
                            let entry = Use(date: date, model: s.model, value: v, key: id)
                            if v.total > 0 {
                                if let i = indices[id] {
                                    recorded[i] = entry
                                } else {
                                    indices[id] = recorded.count
                                    recorded.append(entry)
                                }
                            }
                        }
                        if a["isMeta"] as? Bool != true {
                            let text = message.texts("content")
                            if kind == "user" {
                                let count = s.lines.count
                                Self.appendClaudeUser(a, text: text, images: images(message), date: date, to: &s)
                                if s.lines.count > count && s.lines.last?.user == true { s.activity = .working }
                            } else {
                                s.append(text, user: false, date: date, key: a.str("uuid"), images: images(message))
                            }
                        }
                    }
                    s.updated = max(s.updated, date)
                }
            }
        }
        if agent == .codex && !isCodex { return nil }
        if s.lines.isEmpty { s.lines = backup }
        s.usage = recorded.isEmpty ? legacy : recorded
        s.title = custom.isEmpty ? automatic : custom
        if agent == .claude
            && ["<wake ", "<task-notification>", "<system-reminder>"].contains(where: s.title.hasPrefix)
        {
            s.title = ""
        }
        return s
    }
    // Claude Code는 작업 알림과 전달용 XML도 user 레코드에 넣는다.
    private static func appendClaudeUser(
        _ event: JSON, text: String, images: [ChatImage], date: Date, to s: inout Session
    ) {
        let origin = event.obj("origin").str("kind")
        let id = event.str("uuid")
        var body = text.trimmed
        if origin == "task-notification"
            || (body.hasPrefix("<task-notification>") && body.contains("</task-notification>"))
        {
            let status = field("status", in: body) ?? ""
            let label =
                ["completed": "작업 완료", "failed": "작업 실패", "killed": "작업 중단", "stopped": "작업 중단"][status] ?? "작업 알림"
            let summary = field("summary", in: body) ?? field("result", in: body) ?? label
            s.append(unescape(summary), user: false, date: date, key: id, activity: label)
            return
        }
        guard event["isCompactSummary"] as? Bool != true, event.str("promptSource") != "system",
            origin.isEmpty || origin == "human"
        else { return }
        if body.hasPrefix("<wake ") || body.hasPrefix("<wake>") {
            // 대화 맥락으로 같이 온 과거 메시지는 다시 표시하지 않는다.
            let pattern = #"<message\b(?=[^>]*\btrigger="true")(?=[^>]*\bfrom="human[^"]*")[^>]*>"#
            guard let start = body.range(of: pattern, options: .regularExpression),
                let end = body.range(of: "</message>", range: start.upperBound..<body.endIndex)
            else { return }
            body = unescape(String(body[start.upperBound..<end.lowerBound])).trimmed
        }
        while body.hasPrefix("<system-reminder>"), let end = body.range(of: "</system-reminder>") {
            body = String(body[end.upperBound...]).trimmed
        }
        if [
            "<local-command-stdout>", "<local-command-stderr>", "<local-command-caveat>", "<relay>",
            "<system-reminder>",
        ].contains(where: body.hasPrefix) {
            return
        }
        if body.hasPrefix("<command-name>") || body.hasPrefix("<command-message>") {
            guard let command = field("command-name", in: body) else { return }
            body = command + (field("command-args", in: body).map { " " + $0 } ?? "")
        }
        s.append(body, user: true, date: date, key: id, images: images)
    }
    private static func field(_ name: String, in text: String) -> String? {
        guard let start = text.range(of: "<\(name)>"),
            let end = text.range(of: "</\(name)>", range: start.upperBound..<text.endIndex)
        else { return nil }
        return String(text[start.upperBound..<end.lowerBound]).trimmed
    }
    private static func unescape(_ text: String) -> String {
        text.replacingOccurrences(of: "&lt;", with: "<").replacingOccurrences(of: "&gt;", with: ">")
            .replacingOccurrences(of: "&quot;", with: "\"").replacingOccurrences(of: "&apos;", with: "'")
            .replacingOccurrences(of: "&#39;", with: "'").replacingOccurrences(of: "&amp;", with: "&")
    }
    static func claudeLimit(_ a: JSON, date: Date) -> Limits {
        let r = a.obj("rate_limit_info")
        var result = Limits()
        let windows = r.obj("unifiedWindows")
        for (name, minutes) in [("five_hour", 300), ("seven_day", 10080)] {
            let window = windows[name] as? JSON ?? (r.str("rateLimitType") == name ? r : [:])
            guard let amount = (window["utilization"] as? NSNumber)?.doubleValue else { continue }
            let reset = window.num("resetsAt") > 0 ? window.num("resetsAt") : window.num("resets_at")
            // 스트림 이벤트는 0~1 범위의 사용 비율을 보낸다.
            result.add(minutes, amount * 100, reset, date)
        }
        return result
    }
}
