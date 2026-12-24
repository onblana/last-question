import Foundation
import SQLite3

private final class Database {
    var db: OpaquePointer?
    init?(_ url: URL) {
        let hasWAL = FileManager.default.fileExists(atPath: url.path + "-wal")
        let path = hasWAL ? url.path : url.absoluteString + "?immutable=1"
        guard sqlite3_open_v2(path, &db, SQLITE_OPEN_READONLY | SQLITE_OPEN_URI, nil) == SQLITE_OK else { return nil }
        sqlite3_busy_timeout(db, 600)
    }
    deinit { sqlite3_close(db) }
    @discardableResult func rows(_ query: String, id: String? = nil, _ body: ([String]) -> Void) -> Bool {
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(db, query, -1, &statement, nil) == SQLITE_OK else { return false }
        defer { sqlite3_finalize(statement) }
        if let id {
            let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
            guard sqlite3_bind_text(statement, 1, id, -1, transient) == SQLITE_OK else { return false }
        }
        while true {
            let status = sqlite3_step(statement)
            if status != SQLITE_ROW { return status == SQLITE_DONE }
            body(
                (0..<sqlite3_column_count(statement)).map { column in
                    sqlite3_column_text(statement, column).map { String(cString: $0) } ?? ""
                })
        }
    }
}
private struct Stamp: Equatable {
    let date: Date
    let bytes: Int
    init?(_ url: URL) {
        guard let r = try? url.resourceValues(forKeys: [.contentModificationDateKey, .fileSizeKey]),
            let d = r.contentModificationDate
        else { return nil }
        date = d
        bytes = r.fileSize ?? 0
    }
}
// 한 직렬 큐에서만 스캔하고 병렬 읽기 결과는 잠금으로 보호한다.
final class Library: @unchecked Sendable {
    let home: URL
    let fm = FileManager.default
    private var cache = [URL: (Stamp, Session?)]()
    private var openRecords = [Session]()
    private var dbStamp = [Stamp?]()
    private var lastNames = [String: String]()
    private var lastErrors = [String]()
    private let zstd = ["/opt/homebrew/bin/zstd", "/usr/local/bin/zstd", "/usr/bin/zstd"].first {
        FileManager.default.isExecutableFile(atPath: $0)
    }
    init(home: URL = FileManager.default.homeDirectoryForCurrentUser) { self.home = home }

    private func load(_ url: URL) throws -> Data {
        if url.pathExtension != "zst" { return try Data(contentsOf: url) }
        guard let zstd else { throw CocoaError(.fileReadUnsupportedScheme) }
        let decoder = Process()
        let output = Pipe()
        decoder.executableURL = URL(fileURLWithPath: zstd)
        decoder.arguments = ["-dcq", "--", url.path]
        decoder.standardOutput = output
        decoder.standardError = FileHandle.nullDevice
        let finish = DispatchSemaphore(value: 0)
        decoder.terminationHandler = { _ in finish.signal() }
        try decoder.run()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        finish.wait()
        guard decoder.terminationStatus == 0 else { throw CocoaError(.fileReadCorruptFile) }
        return data
    }
    // 세션 이름만 읽고 대화 및 토큰은 원본 로그에서 집계한다.
    private func names() -> [String: String] {
        var result = [String: String]()
        if let data = try? Data(contentsOf: home.appendingPathComponent(".codex/session_index.jsonl")) {
            for line in data.split(separator: 10) {
                if let j = try? JSONSerialization.jsonObject(with: line) as? JSON {
                    result[j.str("id")] = j.str("thread_name")
                }
            }
        }
        let url = home.appendingPathComponent(".codex/state_5.sqlite")
        if fm.fileExists(atPath: url.path), let db = Database(url) {
            db.rows("SELECT id, coalesce(nullif(name,''),title) FROM threads WHERE archived=0") { row in
                if !row[1].isEmpty { result[row[0]] = row[1].shortTitle }
            }
        }
        return result
    }
    static func imagePart(_ url: URL, id: String) -> JSON? {
        var result: JSON?
        Database(url)?.rows("SELECT data FROM part WHERE id=?", id: id) { row in
            result = try? JSONSerialization.jsonObject(with: Data(row[0].utf8)) as? JSON
        }
        return result
    }
    private func openCode(_ url: URL) -> [Session]? {
        guard let db = Database(url) else { return nil }
        var map = [String: Session]()
        func date(_ ms: String) -> Date { Date(timeIntervalSince1970: (Double(ms) ?? 0) / 1000) }
        guard
            db.rows(
                "SELECT id,title,directory,time_updated,parent_id FROM session WHERE time_archived IS NULL",
                { row in
                    map[row[0]] = Session(
                        agent: .opencode, uid: row[0], title: row[1], cwd: row[2], updated: date(row[3]),
                        subagent: !row[4].isEmpty, parentUID: row[4].isEmpty ? nil : row[4])
                })
        else { return nil }
        guard
            db.rows(
                "SELECT session_id,id,time_created,data FROM message ORDER BY time_created,id",
                { row in
                    guard map[row[0]] != nil,
                        let msg = try? JSONSerialization.jsonObject(with: Data(row[3].utf8)) as? JSON,
                        msg.str("role") == "assistant"
                    else { return }
                    let u = msg.obj("tokens")
                    let c = u.obj("cache")
                    let input = u.num("input") + c.num("read") + c.num("write")
                    let output =
                        u.num("total") >= input && u.num("total") > 0
                        ? u.num("total") - input : u.num("output") + u.num("reasoning")
                    let model = msg.str("modelID")
                    map[row[0]]?.model = model
                    if input + output > 0 {
                        map[row[0]]?.usage.append(
                            Use(
                                date: date(row[2]), model: model, value: Tokens(input: input, output: output),
                                key: row[1]))
                    }
                })
        else { return nil }
        // 메시지별로 이미지 위치만 기억하고 표시할 때 실제 데이터를 읽는다.
        var pictures = [String: [ChatImage]]()
        db.rows(
            """
            SELECT message_id,id FROM part WHERE json_extract(data,'$.type')='file'
            AND (json_extract(data,'$.mime') LIKE 'image/%' OR json_extract(data,'$.url') LIKE 'data:image/%')
            AND coalesce(json_extract(data,'$.synthetic'),0)=0 ORDER BY time_created,id
            """
        ) { row in
            pictures[row[0], default: []].append(.openCode(url, row[1]))
        }
        guard
            db.rows(
                """
                SELECT p.session_id,p.id,p.time_created,json_extract(m.data,'$.role'),json_extract(p.data,'$.text'),p.message_id
                FROM part p JOIN message m ON m.id=p.message_id
                WHERE json_extract(p.data,'$.type')='text' AND coalesce(json_extract(p.data,'$.synthetic'),0)=0
                ORDER BY p.time_created,p.id
                """,
                { row in
                    map[row[0]]?.append(
                        row[4], user: row[3] == "user", date: date(row[2]), key: row[1],
                        images: pictures.removeValue(forKey: row[5]) ?? [])
                })
        else { return nil }
        return Array(map.values)
    }
    func scan(force: Bool = false, preview: ((Snapshot) -> Void)? = nil) -> Snapshot? {
        var errors = [String]()
        var files = [(url: URL, stamp: Stamp, agent: Agent)]()
        var paths = Set<URL>()
        for (agent, path) in [(Agent.codex, ".codex/sessions"), (.claude, ".claude/projects")] {
            let root = home.appendingPathComponent(path)
            guard fm.fileExists(atPath: root.path) else { continue }
            guard
                let enumerator = fm.enumerator(
                    at: root,
                    includingPropertiesForKeys: [.fileSizeKey, .contentModificationDateKey, .isSymbolicLinkKey],
                    options: [.skipsHiddenFiles],
                    errorHandler: { _, _ in
                        errors.append("\(agent.title) 폴더 일부를 읽을 수 없습니다.")
                        return true
                    })
            else { continue }
            for case let url as URL in enumerator {
                guard url.pathExtension == "jsonl" || url.lastPathComponent.hasSuffix(".jsonl.zst"),
                    (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
                    let stamp = Stamp(url)
                else { continue }
                paths.insert(url)
                if cache[url]?.0 != stamp { files.append((url, stamp, agent)) }
            }
        }
        var changed = force || !files.isEmpty || cache.count != paths.count
        cache = cache.filter { paths.contains($0.key) }
        let titles = names()
        if titles != lastNames {
            changed = true
            lastNames = titles
        }
        let db = home.appendingPathComponent(".local/share/opencode/opencode.db")
        let stamps = [Stamp(db), Stamp(URL(fileURLWithPath: db.path + "-wal"))]
        if dbStamp != stamps || force {
            if stamps[0] == nil {
                openRecords = []
                dbStamp = stamps
            } else if let items = openCode(db) {
                openRecords = items
                dbStamp = stamps
            } else {
                errors.append("OpenCode 데이터베이스를 읽을 수 없습니다.")
                dbStamp = []
            }
            changed = true
        }
        func snapshot() -> Snapshot {
            var items = cache.values.compactMap { $0.1 }
            for i in items.indices where items[i].agent == .codex {
                items[i].title = titles[items[i].uid] ?? ""
            }
            return Snapshot(items + openRecords, errors: errors)
        }
        files.sort { $0.stamp.date > $1.stamp.date }
        let lock = NSLock()
        var failures = 0
        func parse(_ group: ArraySlice<(url: URL, stamp: Stamp, agent: Agent)>) {
            let workers = min(4, group.count)
            DispatchQueue.concurrentPerform(iterations: workers) { worker in
                let parser = Transcript()
                for i in stride(from: group.startIndex + worker, to: group.endIndex, by: workers) {
                    autoreleasepool {
                        let f = group[i]
                        do {
                            let session = parser.read(
                                try self.load(f.url), agent: f.agent, file: f.url, fallback: f.stamp.date)
                            lock.lock()
                            self.cache[f.url] = (f.stamp, session)
                            lock.unlock()
                        } catch {
                            lock.lock()
                            failures += 1
                            lock.unlock()
                        }
                    }
                }
            }
        }
        if cache.isEmpty && files.count > 24, let preview {
            parse(files.prefix(24))
            preview(snapshot())
            parse(files.dropFirst(24))
        } else {
            parse(files[...])
        }
        if failures > 0 { errors.append("기록 \(failures)개를 읽지 못했습니다." + (zstd == nil ? " zstd가 필요합니다." : "")) }
        if errors != lastErrors {
            changed = true
            lastErrors = errors
        }
        return changed ? snapshot() : nil
    }
}
