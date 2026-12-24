import AppKit
import Foundation
import SQLite3

// 테스트는 로컬 예시 데이터와 임시 실행 파일만 사용한다.
func check(_ value: Bool, _ label: String) {
    guard value else { fatalError("실패 \(label)") }
    print("통과  \(label)")
}
let temp = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
try FileManager.default.createDirectory(at: temp, withIntermediateDirectories: true)
defer { try? FileManager.default.removeItem(at: temp) }
let codexDir = temp.appendingPathComponent(".codex/sessions")
try FileManager.default.createDirectory(at: codexDir, withIntermediateDirectories: true)
let codexFile = codexDir.appendingPathComponent("conversation.jsonl")
let uid = UUID().uuidString
let meta = """
    {"timestamp":"2026-01-05T09:00:00.000Z","type":"session_meta","payload":{"id":"\(uid)","cwd":"/work/test"}}
    {"timestamp":"2026-01-05T09:00:00.000Z","type":"turn_context","payload":{"model":"test-model"}}
    {"timestamp":"2026-01-05T09:00:01.000Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","id":"a","content":[{"type":"text","text":"질문"}]}}}
    {"timestamp":"2026-01-05T09:00:02.000Z","type":"event_msg","payload":{"type":"item_completed","item":{"type":"AgentMessage","id":"b","content":[{"type":"text","text":"답변"}]}}}
    """
let usage = """
    {"timestamp":"2026-01-05T09:00:03.000Z","type":"event_msg","payload":{"type":"token_count","info":{"total_token_usage":{"input_tokens":700,"output_tokens":203},"last_token_usage":{"input_tokens":90,"output_tokens":10,"total_tokens":100},"model_context_window":400},"rate_limits":{"primary":{"window_minutes":300,"used_percent":12,"resets_at":1999999999},"secondary":{"window_minutes":10080,"used_percent":26,"resets_at":1999999999}}}}
    """
let modern = """
    {"timestamp":"2026-01-05T09:00:03.000Z","type":"token_usage_record","payload":{"model":"test-model","response_id":"response_1","usage":{"input_tokens":90,"cached_input_tokens":50,"output_tokens":10}}}
    """
let record = [meta, usage, usage].joined(separator: "\n")
try Data(record.utf8).write(to: codexFile)
let library = Library(home: temp)
let initial = library.scan()!
let one = initial.sessions[0]
check(one.tokens.total == 100 && one.lines.map(\.text) == ["질문", "답변"], "Codex 누적값 중복 및 계승 토큰 제외")
check(one.limits.short?.percent == 12 && one.limits.week?.percent == 26 && one.context == 0.25, "사용 한도 및 컨텍스트")
check(library.scan() == nil, "변경 없는 파일 재사용")
try Data((record + "\n" + modern + "\n" + modern + "\n{").utf8).write(to: codexFile)
let changed = library.scan()!
check(changed.sessions[0].tokens == Tokens(input: 90, output: 10), "신규 기록 우선, 중복 응답과 미완성 줄 무시")
let now = ISO8601DateFormatter().date(from: "2026-01-05T09:00:05Z")!
let stats = Stats(changed, agent: .codex, count: 7, now: now)
check(
    stats.total.total == 100 && stats.bars.last?.total == 100 && stats.folders.first?.id == "/work/test"
        && stats.models.first?.id == "test-model", "날짜, 폴더, 모델 집계")
check(
    Stats(changed, agent: .claude, count: 7, now: now).total.total == 0
        && Stats(changed, agent: nil, count: 7, now: now.addingTimeInterval(8 * 86400)).total.total == 0, "에이전트와 기간 필터")
let claude = """
    {"type":"user","sessionId":"\(uid)","message":{"content":"질문"}}
    {"type":"assistant","uuid":"1","message":{"model":"m","id":"request","content":[{"type":"thinking","thinking":"비공개"}],"usage":{"input_tokens":2,"output_tokens":2}}}
    {"type":"assistant","uuid":"2","message":{"model":"m","id":"request","content":[{"type":"text","text":"답변"}],"usage":{"input_tokens":2,"cache_read_input_tokens":4,"cache_creation_input_tokens":3,"output_tokens":5}}}
    """
let result = Transcript().read(Data(claude.utf8), agent: .claude, file: codexFile, fallback: now)!
check(
    result.lines.map(\.text) == ["질문", "답변"] && result.usage.count == 1
        && result.usage.first?.value == Tokens(input: 9, output: 5), "Claude 분할 응답과 캐시 입력 집계")
let event: JSON = [
    "rate_limit_info": ["rateLimitType": "seven_day", "utilization": 0.47, "resetsAt": 1_999_999_999] as JSON
]
check(Transcript.claudeLimit(event, date: now).week?.label == "47%", "Claude 한도 이벤트 변환")
let tool = temp.appendingPathComponent("fake-cli")
for agent in Agent.allCases {
    let sid = agent == .opencode ? "ses_12345" : uid
    let output: String
    switch agent {
    case .codex:
        output = """
            {"type":"thread.started","thread_id":"\(sid)"}
            {"type":"item.completed","item":{"type":"agent_message","text":"성공"}}
            """
    case .claude:
        output = """
            {"type":"result","session_id":"\(sid)","result":"성공","is_error":false}
            """
    case .opencode:
        output = """
            {"type":"text","sessionID":"\(sid)","part":{"text":"성공"}}
            """
    }
    for session in [nil, sid] {
        let expected: String
        switch agent {
        case .codex: expected = "exec --json --skip-git-repo-check " + (session == nil ? "" : "resume \(sid) ") + "-"
        case .claude: expected = "-p --output-format stream-json --verbose" + (session == nil ? "" : " --resume \(sid)")
        case .opencode: expected = "run --format json" + (session == nil ? "" : " --session \(sid)")
        }
        let script = """
            #!/bin/sh
            test "$*" = "\(expected)" || exit 21
            test "$(cat)" = '질문 $(echo 안녕)' || exit 22
            cat <<'END'
            \(output)
            END
            """
        try Data(script.utf8).write(to: tool)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
        let req = Command(agent: agent, uid: session, folder: temp.path, prompt: "질문 $(echo 안녕)")
        var response: StreamEvent?
        try req.run(executable: tool.path, process: Process()) { response = $0 }
        let until = Date().addingTimeInterval(5)
        while response == nil && Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        check(
            response?.uid == sid && response?.answer == "성공" && response?.error.isEmpty == true,
            "\(agent.title) 모의 CLI \(session == nil ? "새 대화" : "이어 보내기")")
    }
}
check(!Command(agent: .codex, uid: "--help", folder: temp.path, prompt: "").validID, "잘못된 세션 ID 거부")

let data = #"""
    {"type":"control_response","response":{"request_id":"last-question-usage","subtype":"success","response":{"rate_limits_available":true,"rate_limits":{"five_hour":{"utilization":9,"resets_at":"2026-12-23T01:50:00+00:00"},"seven_day":{"utilization":11,"resets_at":"2026-12-26T11:00:00.500Z"}}}}}
    """#
let parsed = ClaudeUsage.decode(Data(data.utf8), at: now)
check(parsed?.short?.label == "9%" && parsed?.week?.label == "11%", "Claude get_usage의 백분율 및 두 초기화 시각")
let missing = data.replacingOccurrences(of: "\"five_hour\"", with: "\"other\"")
check(
    ClaudeUsage.decode(Data(missing.utf8), at: now)?.short == nil
        && ClaudeUsage.decode(Data(missing.utf8), at: now)?.week?.label == "11%", "없는 한도는 0%로 표시하지 않음")
let windows: JSON = [
    "five_hour": ["utilization": 0.12, "resetsAt": 1_999_999_999] as JSON,
    "seven_day": ["utilization": 0.15, "resetsAt": 1_999_999_999] as JSON,
]
var streamed = Transcript.claudeLimit(["rate_limit_info": ["unifiedWindows": windows]], date: now.addingTimeInterval(1))
streamed.merge(parsed!)
check(streamed.short?.label == "12%" && streamed.week?.label == "15%", "스트림이 늦게 끝난 조회보다 최신일 때 유지")
let input = #"""
    {"type":"user","origin":{"kind":"human"},"message":{"content":"<wake reason=\"mention\"><project><message trigger=\"false\" from=\"human\">이전 문장</message><message trigger=\"true\" from=\"human\">내 질문 &amp; 확인</message></project><system-note>메타</system-note></wake>"}}
    {"type":"user","origin":{"kind":"task-notification"},"promptSource":"system","message":{"content":"<task-notification><task-id>1</task-id><status>completed</status><summary>실행 &amp;&amp; 완료</summary></task-notification>"}}
    {"type":"user","message":{"content":[{"type":"text","text":"<task-notification><status>failed</status><summary>실패</summary></task-notification>"}]}}
    {"type":"user","isCompactSummary":true,"message":{"content":"내부 압축 요약"}}
    {"type":"user","message":{"content":"<system-reminder>내부</system-reminder>두 번째 질문"}}
    {"type":"user","message":{"content":"문서에 <task-notification> 문구가 있어요."}}
    {"type":"user","message":{"content":[{"type":"tool_result","content":"도구 로그"}]}}
    {"type":"user","promptSource":"system","message":{"content":"시스템"}}
    """#
let clean = Transcript().read(Data(input.utf8), agent: .claude, file: codexFile, fallback: now)!
check(
    clean.name == "내 질문 & 확인"
        && clean.lines.filter(\.user).map(\.text) == ["내 질문 & 확인", "두 번째 질문", "문서에 <task-notification> 문구가 있어요."],
    "실제 사용자 문장과 세션 제목 복원")
check(
    clean.lines.compactMap(\.activity) == ["작업 완료", "작업 실패"] && clean.lines.count == 5
        && clean.lines[1].text == "실행 && 완료" && !clean.lines[1].user, "작업 알림과 내부 로그를 사용자 메시지에서 분리")

let busy = Command(agent: .codex, uid: uid, folder: temp.path, prompt: "새 메시지")
let conflict = "thread/resume failed: thread \(uid) already has an active writer"
let ignoreProgram = temp.appendingPathComponent("no-such-program").path
let started = StreamEvent(error: conflict, started: true)
check(busy.enqueueIfBusy(started, executable: ignoreProgram, environment: [:]).error == conflict, "이미 시작한 턴 중복 등록 방지")
let denied = StreamEvent(error: "permission denied")
check(busy.enqueueIfBusy(denied, executable: ignoreProgram, environment: [:]).error == denied.error, "권한 오류 재전송 방지")
let other = StreamEvent(error: "thread \(UUID().uuidString) already has an active writer")
check(busy.enqueueIfBusy(other, executable: ignoreProgram, environment: [:]).error == other.error, "다른 세션 충돌 무시")
let item = PendingInput(id: "client1", date: now, text: "같은 문장")
let earlier = Line(id: "a", date: now.addingTimeInterval(-1), user: true, text: item.text)
let different = Line(id: "b", date: now.addingTimeInterval(1), user: true, text: item.text, clientID: "client2")
let matching = Line(id: "c", date: now.addingTimeInterval(2), user: true, text: item.text, clientID: "client1")
check(!item.recorded(in: [earlier, different]) && item.recorded(in: [matching]), "대기 메시지와 기존 동일 문장 구별")
let queueFixture = """
    #!/bin/sh
    if [ "$1" = exec ]; then
        cat >/dev/null
        echo 'Error: \(conflict)' >&2
        exit 1
    fi
    test "$*" = 'app-server --stdio' || exit 4
    IFS= read -r hello
    echo '{"id":1,"result":{}}'
    IFS= read -r initialized
    IFS= read -r request
    client=$(printf '%s' "$request" | /usr/bin/plutil -extract params.clientUserMessageId raw -o - -)
    echo "{\\"id\\":2,\\"result\\":{\\"queuedSubmission\\":{\\"id\\":\\"msg1\\",\\"clientUserMessageId\\":\\"$client\\"}}}"
    """
try Data(queueFixture.utf8).write(to: tool)
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
var queued: StreamEvent?
try busy.run(executable: tool.path, process: Process()) { queued = $0 }
let deadline = Date().addingTimeInterval(5)
while queued == nil && Date() < deadline { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
check(
    queued?.busy == true && queued?.queued == nil, "선택 전에는 자동 전송하지 않음")
let accepted = busy.enqueueIfBusy(queued!, executable: tool.path, environment: ProcessInfo.processInfo.environment)
check(
    accepted.queued?.text == busy.prompt && accepted.uid == uid && accepted.error.isEmpty,
    "세션 충돌 시 같은 대화 대기열의 승인 확인")
var copy = busy
copy.fork = true
check(
    copy.args == ["exec", "--json", "--skip-git-repo-check", "fork", uid, "-"]
        && !copy.isWriterConflict(StreamEvent(error: conflict)), "복사본 전송과 자동 재시도 방지")

let png = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
let local = temp.appendingPathComponent("Last Question-Icon.png")
try Data(base64Encoded: png)!.write(to: local)
let markdown = "앞\n\n![새 앱 아이콘](\(local.absoluteString.dropFirst(7)))\n\n뒤"
let expectedImage = ChatImage.file(local.standardizedFileURL)
check(
    ChatPart.split(markdown, folder: "") == [.text("앞"), .image(expectedImage, "새 앱 아이콘"), .text("뒤")],
    "공백이 있는 절대 경로와 이미지 앞뒤 문장 유지")
check(
    ChatPart.split("![](./Last%20Question-Icon.png)![아이콘](\(local.absoluteString))", folder: temp.path)
        == [.image(expectedImage, ""), .image(expectedImage, "아이콘")]
        && expectedImage.thumbnail(maxPixels: 64)?.width == 1, "작업 폴더 상대 경로와 파일 URL, 여러 이미지 읽기")
let literal = """
    [링크](/tmp/icon.png) `![예시](/tmp/test.png)`
    ```md
    ![코드](/tmp/test.png)
    ```
    ![원격](https://example.com/a.png) ![원격](file://example.com/b.png)
    """
check(ChatPart.split(literal, folder: temp.path) == [.text(literal)], "코드 예시, 일반 링크, 외부 URL 유지")
check(
    ChatImage.file(temp.appendingPathComponent("missing.png")).thumbnail(maxPixels: 64) == nil
        && ChatImage.bytes(Data("invalid".utf8)).thumbnail(maxPixels: 64) == nil, "누락되거나 손상된 파일 무시")
let photoFile = temp.appendingPathComponent("images.jsonl")
let photos = """
    {"type":"user","message":{"content":[{"type":"image","source":{"type":"base64","media_type":"image/png","data":"\(png)"}}]}}
    {"type":"assistant","message":{"content":[{"type":"text","text":"그림"},{"type":"image","source":{"type":"base64","media_type":"image/png","data":"\(png)"}}]}}
    {"type":"user","isMeta":true,"message":{"content":[{"type":"image","source":{"type":"base64","media_type":"image/png","data":"\(png)"}}]}}
    """
try Data(photos.utf8).write(to: photoFile)
let pics = Transcript().read(Data(photos.utf8), agent: .claude, file: photoFile, fallback: now)!
check(
    pics.lines.count == 2 && pics.lines.map(\.user) == [true, false]
        && pics.lines.allSatisfy { $0.images.count == 1 && $0.images.first?.thumbnail(maxPixels: 64) != nil },
    "Claude 이미지 단독 첨부, 답변 속 첨부, 내부 기록 제외")
let attached = """
    \(meta)
    {"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"첨부"},{"type":"input_text","text":"<image name=1>"},{"type":"input_image","image_url":"data:image/png;base64,\(png)"},{"type":"input_text","text":"</image>"}]}}
    {"type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","id":"c","content":[{"type":"text","text":"첨부"},{"type":"local_image","path":"/missing.png"}]}}}
    {"type":"event_msg","payload":{"type":"item_completed","item":{"type":"UserMessage","id":"d","content":[{"type":"local_image","path":"\(local.path)"}]}}}
    """
try Data(attached.utf8).write(to: photoFile)
let images = Transcript().read(Data(attached.utf8), agent: .codex, file: photoFile, fallback: now)!
check(
    images.lines.count == 4
        && images.lines.suffix(2).allSatisfy {
            $0.images.count == 1 && $0.images.first?.thumbnail(maxPixels: 64) != nil
        }, "Codex 임시 파일 삭제 후 원본 복원과 이미지 단독 메시지")

let board = NSPasteboard.withUniqueName()
defer { board.releaseGlobally() }
board.setString("텍스트", forType: .string)
check(Attachment.read(board) == nil, "일반 텍스트 붙여넣기는 입력창에 전달")
board.clearContents()
board.setData(Data(base64Encoded: png)!, forType: .png)
let pasted = Attachment.read(board) ?? []
check(pasted.count == 1 && pasted[0].mime == "image/png", "클립보드 이미지와 미리보기")
board.clearContents()
board.writeObjects([local as NSURL])
check(Attachment.read(board)?.count == 1, "Finder에서 복사한 이미지 파일")
let cliFixture = """
    #!/bin/sh
    set -e
    cat > stdin.txt
    case "$1" in
      exec)
        n=0
        for arg in "$@"; do
          case "$arg" in --image=*) cmp fixture.png "${arg#--image=}"; n=$((n+1));; esac
        done
        test "$n" = 2
        echo '{"type":"thread.started","thread_id":"\(uid)"}'
        ;;
      -p)
        case "$*" in *"--input-format stream-json"*) ;; *) exit 31;; esac
        echo '{"type":"result","session_id":"\(uid)","result":"ok"}'
        ;;
      run)
        n=0
        while [ "$#" -gt 0 ]; do
          if [ "$1" = "--file" ]; then shift; cmp fixture.png "$1"; n=$((n+1)); fi
          shift
        done
        test "$n" = 2
        echo '{"type":"text","sessionID":"ses_12345","part":{"text":"ok"}}'
        ;;
    esac
    """
try Data(cliFixture.utf8).write(to: tool)
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
try pasted[0].data.write(to: temp.appendingPathComponent("fixture.png"))
for agent in Agent.allCases {
    for resume in [false, true] {
        let sid = agent == .opencode ? "ses_12345" : uid
        let req = Command(
            agent: agent, uid: resume ? sid : nil, folder: temp.path, prompt: "사진\n두 장",
            attachments: pasted + pasted)
        var result: StreamEvent?
        try req.run(executable: tool.path, process: Process()) { result = $0 }
        let until = Date().addingTimeInterval(5)
        while result == nil && Date() < until { RunLoop.current.run(until: Date().addingTimeInterval(0.02)) }
        let input = try Data(contentsOf: temp.appendingPathComponent("stdin.txt"))
        let correct: Bool
        if agent == .claude {
            let json = try JSONSerialization.jsonObject(with: input) as! JSON
            let blocks = json.obj("message")["content"] as! [JSON]
            correct =
                blocks.count == 3 && blocks.last?.str("text") == req.prompt
                && blocks.prefix(2).allSatisfy {
                    $0.str("type") == "image" && $0.obj("source").str("media_type") == "image/png"
                        && Data(base64Encoded: $0.obj("source").str("data")) == pasted[0].data
                }
        } else {
            correct =
                input == Data((req.prompt + "\n").utf8)
                && req.args.filter { $0.hasSuffix(".png") }.allSatisfy {
                    !FileManager.default.fileExists(atPath: $0.replacingOccurrences(of: "--image=", with: ""))
                }
        }
        check(
            result?.uid == sid && result?.error.isEmpty == true && correct,
            "\(agent.title) 모의 CLI \(resume ? "기존" : "신규") 이미지 2장과 줄바꿈, 임시 파일 정리")
    }
}
let priorFormat =
    attached.components(separatedBy: "\n").dropLast(2).joined(separator: "\n")
    + "\n" + #"{"type":"event_msg","payload":{"type":"user_message","message":"첨부","local_images":["/missing.png"]}}"#
try Data(priorFormat.utf8).write(to: photoFile)
let restored = Transcript().read(Data(priorFormat.utf8), agent: .codex, file: photoFile, fallback: now)
check(restored?.lines.last?.images.first?.thumbnail(maxPixels: 100) != nil, "Codex CLI 옛 기록의 임시 이미지 복원")
let opendir = temp.appendingPathComponent(".local/share/opencode")
try FileManager.default.createDirectory(at: opendir, withIntermediateDirectories: true)
var db: OpaquePointer?
let sql = """
    CREATE TABLE session(id,title,directory,time_updated,parent_id,time_archived);
    CREATE TABLE message(session_id,id,time_created,data);
    CREATE TABLE part(session_id,id,time_created,data,message_id);
    INSERT INTO session VALUES('ses_12345','제목','/tmp',1,NULL,NULL);
    INSERT INTO session VALUES('ses_child','보조','/tmp',2,'ses_12345',NULL);
    INSERT INTO message VALUES('ses_12345','m',1,'{"role":"user"}');
    INSERT INTO part VALUES('ses_12345','i',1,'{"type":"file","mime":"image/png","url":"data:image/png;base64,\(png)"}','m');
    INSERT INTO part VALUES('ses_12345','t',2,'{"type":"text","text":"사진"}','m');
    """
precondition(sqlite3_open(opendir.appendingPathComponent("opencode.db").path, &db) == SQLITE_OK)
precondition(sqlite3_exec(db, sql, nil, nil, nil) == SQLITE_OK)
sqlite3_close(db)
let openSessions = library.scan(force: true)?.sessions ?? []
let openLine = openSessions.first { $0.id == "opencode:ses_12345" }?.lines.first
check(openSessions.first { $0.id == "opencode:ses_child" }?.parentUID == "ses_12345", "OpenCode 하위 세션 연결")
check(openLine?.text == "사진" && openLine?.images.first?.thumbnail(maxPixels: 100) != nil, "OpenCode 이미지와 메시지 연결")

let queueImages = queueFixture.replacingOccurrences(
    of: "IFS= read -r request", with: "IFS= read -r request\nprintf '%s' \"$request\" > queued.json")
try Data(queueImages.utf8).write(to: tool)
try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: tool.path)
var queuedCommand = busy
queuedCommand.attachments = pasted
let queuedWithImage = queuedCommand.enqueueIfBusy(
    queued!, executable: tool.path, environment: ProcessInfo.processInfo.environment)
let requestJSON =
    try JSONSerialization.jsonObject(with: Data(contentsOf: temp.appendingPathComponent("queued.json"))) as! JSON
let parts = requestJSON.obj("params")["input"] as! [JSON]
check(
    queuedWithImage.queued?.attachments.count == 1
        && parts.first?.str("url") == "data:image/png;base64," + pasted[0].data.base64EncodedString()
        && parts.last?.str("text") == busy.prompt,
    "Codex 대기열에 파일 경로 대신 이미지 데이터 전달")
queuedCommand.fork = true
check(
    queuedCommand.args.contains("fork") && queuedCommand.args.contains(where: { $0.hasPrefix("--image=") }),
    "Codex 복사본에도 이미지 유지")

let formatted = MarkdownBlock.parse(
    """
    네. **아이콘을 채웠습니다.**

    | 변경 전 | 변경 후 |
    |---|---|
    | ![이전](./old.png) | ![이후](./Last%20Question-Icon.png) |
    | | `두 번째` |

    - **OpenCode CLI** 정상
    - 과거 내역

    [Last Question 실행하기](./Last%20Question.app)
    """)
check(
    formatted.count == 5 && String(formatted[0].body.characters) == "네. 아이콘을 채웠습니다."
        && formatted[0].body.runs.contains { $0.inlinePresentationIntent?.contains(.stronglyEmphasized) == true },
    "강조 기호를 제거하고 굵은 글씨 속성 유지")
guard case .table(let comparison) = formatted[1].kind, let left = comparison.rows[1]?[0],
    let right = comparison.rows[1]?[1],
    case .image(_, "이전") = MarkdownSpan.split(left, folder: temp.path).first,
    case .image(let newIcon, "이후") = MarkdownSpan.split(right, folder: temp.path).first
else { fatalError("이미지 비교 표를 읽지 못했습니다.") }
check(
    comparison.columns.count == 2 && comparison.rows[0]?[1].map { String($0.characters) } == "변경 후"
        && newIcon == expectedImage, "이미지가 각 열의 제목 아래에 배치됨")
check(
    comparison.rows[2]?[0] == nil && comparison.rows[2]?[1]?.inlinePresentationIntent?.contains(.code) == true,
    "빈 칸이 있어도 표의 열 위치와 인라인 코드 유지")
check(formatted[2].marker == "•" && formatted[3].marker == "•", "일반 목록 항목 구분")
guard case .text(let fileLink) = MarkdownSpan.split(formatted[4].body, folder: temp.path).first else {
    fatalError("파일 링크를 읽지 못했습니다.")
}
check(
    String(fileLink.characters) == "Last Question 실행하기" && fileLink.link?.isFileURL == true
        && fileLink.link?.lastPathComponent == "Last Question.app", "파일 링크 이름 표시와 공백 복원")
let codeExample = MarkdownBlock.parse(
    """
    ## 사용 예시
    3. 첫째
       - 하위 항목
    4. 둘째

    > 첫 줄
    > 다음 줄

    ```swift
    let raw = "**제목** ![예시](/tmp/file.png)"
    ```
    """)
guard codeExample.count == 6, case .heading(2) = codeExample[0].kind, case .code("swift") = codeExample[5].kind
else { fatalError("제목, 목록, 인용문, 코드 구분 실패") }
check(codeExample[1].marker == "3." && codeExample[2].depth == 2 && codeExample[3].marker == "4.", "번호와 중첩 목록 유지")
guard case .text(let quote) = MarkdownSpan.split(codeExample[4].body, folder: "").first else { fatalError("인용문 누락") }
check(codeExample[4].quoted && String(quote.characters) == "첫 줄\n다음 줄", "인용문 줄바꿈 보존")
check(String(codeExample[5].body.characters).contains("**제목** ![예시](/tmp/file.png)"), "코드 안의 마크다운 원문 보존")
let webImage = MarkdownBlock.parse("![참고](https://example.com/image.png)")
guard case .text(let remote) = MarkdownSpan.split(webImage[0].body, folder: temp.path).first else {
    fatalError("원격 이미지 처리 실패")
}
check(
    remote.link?.scheme == "https"
        && MarkdownSpan.destination(URL(string: "custom://action")!, folder: temp.path) == nil,
    "원격 이미지는 링크로만 표시하고 임의 앱 주소 차단")

// 같은 폴더에 있는 독립 대화와 실제 분기를 구분한다.
let villageTime = Date()
func villageLog(_ rows: String, _ agent: Agent = .codex, _ path: String = "session.jsonl") -> Session {
    Transcript().read(Data(rows.utf8), agent: agent, file: temp.appendingPathComponent(path), fallback: villageTime)!
}
let rootSession = villageLog(
    """
    {"type":"session_meta","payload":{"id":"root","cwd":"/a/demo"}}
    {"type":"event_msg","payload":{"type":"task_started"}}
    """)
let forkSession = villageLog(
    """
    {"type":"session_meta","payload":{"id":"branch","forked_from_id":"root","cwd":"/a/demo"}}
    {"type":"session_meta","payload":{"id":"root","cwd":"/a/demo"}}
    {"type":"event_msg","payload":{"type":"task_started"}}
    {"type":"event_msg","payload":{"type":"task_complete"}}
    """)
let worker = villageLog(
    """
    {"type":"session_meta","payload":{"id":"worker","parent_thread_id":"branch","source":{"subagent":"review"}}}
    {"type":"event_msg","payload":{"type":"turn_aborted"}}
    """)
let nestedWorker = villageLog(
    """
    {"type":"session_meta","payload":{"id":"nested","source":{"subagent":{"thread_spawn":{"parent_thread_id":"worker"}}}}}
    """)
let claudeChild = villageLog(
    """
    {"type":"assistant","sessionId":"root","message":{"content":[{"type":"tool_use"}]}}
    """, .claude, "root/subagents/agent-test.jsonl")
let otherFolder = Session(agent: .claude, uid: "root", cwd: "/b/demo")
let independent = Session(agent: .codex, uid: "another", cwd: "/a/demo")
check(forkSession.uid == "branch" && forkSession.parentUID == "root", "복사된 원본 메타데이터가 분기 정보를 덮어쓰지 않음")
check(Snapshot([claudeChild]).sessions.count == 1, "텍스트가 없는 도구 실행 중에도 하위 주민 표시")
let villageSessions = [rootSession, forkSession, worker, nestedWorker, claudeChild, otherFolder, independent]
let villages = Village.groups(
    sessions: villageSessions, jobs: [:], visible: [forkSession.id, independent.id, rootSession.id], now: villageTime)
check(villages.map(\.id) == ["/a/demo", "/b/demo"], "폴더 이름과 UID가 같아도 경로와 에이전트 구분")
let family = villages[0].residents
check(family.map(\.scale) == [1, 0.5, 0.5, 0.5, 1], "메인은 1배, 여러 단계의 분기와 보조 작업은 모두 0.5배")
check(
    family.map(\.target) == [rootSession.id, forkSession.id, forkSession.id, forkSession.id, independent.id],
    "분기에서 보조 작업 클릭 시 해당 분기로 이동")
check(family.map(\.activity) == [.working, .done, .stopped, .idle, .idle], "Codex 시작, 완료, 중지 구분")
check(
    villages[1].residents.map(\.scale) == [1, 0.5] && villages[1].residents.last?.activity == .working,
    "Claude 백그라운드 보조 작업과 부모 연결")
let oldVillages = Village.groups(
    sessions: villageSessions, jobs: [:], visible: [], now: villageTime.addingTimeInterval(301))
check(oldVillages.isEmpty, "종료 기록이 없는 과거 외부 세션 제외")
let job = Conversation(agent: .codex, folder: "/a/demo", uid: "live", parentUID: "root", process: Process())
let liveVillage = Village.groups(
    sessions: [rootSession], jobs: ["codex:live": job], visible: [], now: villageTime.addingTimeInterval(301))
check(
    liveVillage.first?.residents.map(\.scale) == [1, 0.5] && liveVillage.first?.residents.last?.activity == .working,
    "기록 반영 전 앱 내 분기와 실행 상태")
let orphan = Village.groups(sessions: [forkSession], jobs: [:], visible: [forkSession.id], now: villageTime)
check(orphan.first?.residents.map(\.scale) == [0.5], "원본이 사라져도 분기 크기 유지")

for count in [2, 4, 6] {
    let kids = (0..<count).map {
        Session(agent: .codex, uid: "helper-\($0)", subagent: true, parentUID: rootSession.uid)
    }
    let line = Village.groups(
        sessions: [rootSession] + kids + [independent], jobs: [:],
        visible: [rootSession.id, independent.id], now: villageTime)[0].procession
    check(
        line.count == count + 2 && line[count / 2].id == rootSession.id && line.last?.id == independent.id
            && Set(line.filter(\.child).map(\.id)) == Set(kids.map(\.id)), "하위 주민 \(count)명 양쪽 배치와 독립 세션 분리")
}
for compact in [true, false] {
    let space: CGFloat = compact ? 28 : 62
    let paths = (0..<7).map { VillageWalk(space: space, compact: compact, id: "codex:worker-\($0)") }
    let ticks = stride(from: 0.0, through: 30.0, by: 1.0 / 24).map { t in
        paths.map { $0.step(at: t, activity: .working) }
    }
    check(
        ticks.allSatisfy { row in
            row.allSatisfy { abs($0.x) <= space / 2 && (0..<4).contains($0.frame) && (0...1).contains($0.lift) }
        }, "작업 중인 주민마다 배정된 공간 안에서 이동 · \(compact ? "4분할" : "일반")")
    check(
        ticks.contains { $0[0].walking && $0[0].left } && ticks.contains { $0[0].walking && !$0[0].left }
            && ticks.contains { !$0[0].walking && $0[1].walking }
            && zip(ticks, ticks.dropFirst()).allSatisfy { abs($0[0].x - $1[0].x) < 1.4 },
        "각자 방향을 바꾸고 다른 주민의 작업 중에도 이동")
    let early = paths.map { $0.step(at: 0.2, activity: .working) }
    check(Set(early.map { abs($0.x) }).count > 1 && Set(early.map(\.left)).count == 2, "세션별 속도와 방향 분리")
    let path = paths[0]
    let walking = path.step(at: 0.4, activity: .working)
    for state in [SessionActivity.idle, .waiting, .error, .stopped, .done] {
        let still = path.step(at: 0.4, activity: state)
        check(
            !still.walking && still.lift == 0 && still.x == walking.x && still.left == walking.left,
            "\(state.rawValue) 상태에서는 그 자리에 정지")
    }
}
var firstClock = VillageWalk.Clock()
var secondClock = VillageWalk.Clock()
firstClock.update(running: true, now: villageTime)
secondClock.update(running: true, now: villageTime)
firstClock.update(running: false, now: villageTime.addingTimeInterval(3))
let later = villageTime.addingTimeInterval(27)
check(firstClock.time(at: later) == 3 && secondClock.time(at: later) == 27, "한 주민이 멈춰도 다른 주민의 시간은 흐름")
firstClock.update(running: true, now: later)
check(firstClock.time(at: later.addingTimeInterval(1)) == 4, "같은 위치에서 작업 재개")
let reversedVillage = Village.groups(
    sessions: villageSessions.reversed(), jobs: [:],
    visible: [forkSession.id, independent.id, rootSession.id], now: villageTime)
check(
    reversedVillage.map { $0.procession.map(\.id) } == villages.map { $0.procession.map(\.id) }, "갱신 순서가 바뀌어도 주민 순서 유지")
let firstAnswer = Conversation(agent: .codex, folder: "/a/demo", uid: "saved", villageID: "new-draft", reply: "완료")
let saved = Village.groups(sessions: [], jobs: ["codex:saved": firstAnswer], visible: ["codex:saved"], now: villageTime)
    .first?.residents.first
check(
    saved?.motionID == "new-draft" && saved?.target == "codex:saved" && saved?.activity == .done,
    "첫 답변 후 주민 위치를 보존하고 저장된 대화로 연결")
