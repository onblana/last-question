import Foundation

typealias JSON = [String: Any]
extension Dictionary where Key == String, Value == Any {
    func str(_ key: String) -> String { self[key] as? String ?? "" }
    func obj(_ key: String) -> JSON { self[key] as? JSON ?? [:] }
    func num(_ key: String) -> Int { (self[key] as? NSNumber)?.intValue ?? 0 }
    func texts(_ key: String) -> String {
        if let s = self[key] as? String { return s }
        return (self[key] as? [JSON] ?? []).compactMap { block -> String? in
            guard ["text", "input_text", "output_text", "Text"].contains(block.str("type")) else { return nil }
            return block.str("text")
        }.joined(separator: "\n")
    }
}
extension String {
    var trimmed: String { trimmingCharacters(in: .whitespacesAndNewlines) }
    var shortTitle: String {
        String(prefix(140)).split(whereSeparator: \.isWhitespace).joined(separator: " ")
    }
    var folderName: String { isEmpty ? "폴더 미상" : URL(fileURLWithPath: self).lastPathComponent }
}
extension Int {
    var compact: String {
        let n = Double(self)
        for (size, suffix) in [(1e9, "B"), (1e6, "M"), (1e3, "K")] where n >= size {
            return String(format: n / size >= 100 ? "%.0f" : "%.1f", n / size) + suffix
        }
        return String(self)
    }
}
extension Date {
    var clock: String { formatted(.dateTime.hour(.twoDigits(amPM: .omitted)).minute(.twoDigits)) }
    var dayLabel: String {
        let c = Calendar.current.dateComponents([.month, .day], from: self)
        return "\(c.month ?? 0)/\(c.day ?? 0)"
    }
}
enum Agent: String, CaseIterable, Identifiable, Hashable {
    case codex, claude, opencode
    var id: String { rawValue }
    var title: String {
        switch self {
        case .codex: return "Codex"
        case .claude: return "Claude Code"
        case .opencode: return "OpenCode"
        }
    }
    var path: String? {
        let paths =
            self == .codex
            ? [
                "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex",
                "/Applications/Codex.app/Contents/Resources/codex",
            ] : []
        return (paths + Self.search.map { $0 + "/" + rawValue }).first {
            FileManager.default.isExecutableFile(atPath: $0)
        }
    }
    static let home = FileManager.default.homeDirectoryForCurrentUser.path
    static let search = [
        home + "/.local/bin", "/opt/homebrew/bin", "/usr/local/bin", home + "/.opencode/bin", home + "/.bun/bin",
        home + "/.npm-global/bin", "/usr/bin", "/bin", "/usr/sbin", "/sbin",
    ]
}

struct Tokens: Equatable {
    var input = 0
    var output = 0
    var total: Int { input + output }
    static func + (a: Self, b: Self) -> Self { Self(input: a.input + b.input, output: a.output + b.output) }
}
struct Use {
    let date: Date
    let model: String
    let value: Tokens
    let key: String
}
struct Limit: Equatable {
    let percent: Double
    let reset: Date
    let observed: Date
    var label: String { "\(Int(percent.rounded()))%" }
    var valid: Bool { reset > Date() }
}
struct Limits: Equatable {
    var short: Limit?
    var week: Limit?
    mutating func merge(_ other: Self) {
        if let a = other.short, a.observed >= short?.observed ?? .distantPast { short = a }
        if let b = other.week, b.observed >= week?.observed ?? .distantPast { week = b }
    }
    mutating func add(_ minutes: Int, _ percent: Any?, _ reset: Int, _ date: Date) {
        guard let p = (percent as? NSNumber)?.doubleValue, p >= 0, p <= 100, reset > 0 else { return }
        let limit = Limit(percent: p, reset: Date(timeIntervalSince1970: Double(reset)), observed: date)
        if minutes == 300 { merge(Self(short: limit)) }
        if minutes == 10080 { merge(Self(week: limit)) }
    }
}
struct Line: Identifiable {
    let id: String
    let date: Date
    let user: Bool
    let text: String
    var activity: String? = nil
    var clientID: String? = nil
    var images: [ChatImage] = []
}
enum SessionActivity: String {
    case idle = "쉬는 중"
    case working = "작업 중"
    case waiting = "대기 중"
    case done = "완료"
    case stopped = "중지"
    case error = "확인 필요"
}
struct Session: Identifiable {
    let agent: Agent
    var uid: String
    var id: String { agent.rawValue + ":" + uid }
    var title = ""
    var cwd = ""
    var model = ""
    var updated = Date.distantPast
    var subagent = false
    var parentUID: String?
    var activity = SessionActivity.idle
    var lines: [Line] = []
    var usage: [Use] = []
    var limits = Limits()
    var context: Double?
    var tokens = Tokens()
    var name: String { title.isEmpty ? (lines.first(where: \.user)?.text.shortTitle ?? cwd.folderName) : title }
    mutating func append(
        _ message: String, user: Bool, date: Date, key: String, activity: String? = nil, clientID: String? = nil,
        images: [ChatImage] = []
    ) {
        let text = message.trimmed
        guard !text.isEmpty || !images.isEmpty else { return }
        lines.append(
            Line(
                id: key.isEmpty ? UUID().uuidString : key, date: date, user: user,
                text: text.isEmpty ? "첨부 이미지" : text, activity: activity, clientID: clientID, images: images))
    }
}
struct Snapshot {
    var sessions: [Session] = []
    var limits: [Agent: Limits] = [:]
    var errors = [String]()
    var updated = Date()
    init(_ fragments: [Session] = [], errors: [String] = []) {
        self.errors = errors
        var seen = Set<String>()
        let groups = Dictionary(grouping: fragments, by: \.id)
        // 원본과 복제본에 같은 응답이 있으면 먼저 생성된 세션으로 집계한다.
        for parts in groups.values.sorted(by: { a, b in
            let x = a.compactMap { $0.lines.first?.date }.min() ?? .distantFuture
            let y = b.compactMap { $0.lines.first?.date }.min() ?? .distantFuture
            return x == y ? (a.first?.id ?? "") < (b.first?.id ?? "") : x < y
        }) {
            let sorted = parts.sorted { $0.updated < $1.updated }
            guard var session = sorted.last else { continue }
            session.parentUID = sorted.reversed().compactMap(\.parentUID).first
            var lineIDs = Set<String>()
            session.lines = sorted.flatMap(\.lines).filter { lineIDs.insert($0.id).inserted }
            session.usage = sorted.flatMap(\.usage).filter {
                $0.key.isEmpty || seen.insert(session.agent.rawValue + ":" + $0.key).inserted
            }
            session.tokens = session.usage.reduce(Tokens()) { $0 + $1.value }
            for part in sorted { limits[session.agent, default: Limits()].merge(part.limits) }
            if !session.lines.isEmpty || !session.usage.isEmpty || !session.title.isEmpty
                || (session.subagent && session.parentUID != nil && session.activity == .working)
            {
                sessions.append(session)
            }
        }
        sessions.sort { $0.updated > $1.updated }
    }
}
struct Metric: Identifiable {
    let id: String
    let tokens: Tokens
}
struct Stats {
    var days: [Date]
    var bars: [Tokens]
    var total = Tokens()
    var folders = [Metric]()
    var models = [Metric]()
    var byAgent: [Agent: Tokens] = [:]
    init(_ snapshot: Snapshot, agent: Agent?, count: Int, now: Date = Date()) {
        let cal = Calendar.current
        let today = cal.startOfDay(for: now)
        days = (1...count).map { cal.date(byAdding: .day, value: $0 - count, to: today)! }
        bars = Array(repeating: Tokens(), count: count)
        var f = [String: Tokens]()
        var m = [String: Tokens]()
        var index = [Date: Int]()
        for (i, day) in days.enumerated() { index[day] = i }
        for s in snapshot.sessions where agent == nil || agent == s.agent {
            for u in s.usage where u.date >= days[0] && u.date <= now {
                guard let i = index[cal.startOfDay(for: u.date)] else { continue }
                bars[i] = bars[i] + u.value
                total = total + u.value
                f[s.cwd] = (f[s.cwd] ?? Tokens()) + u.value
                m[u.model] = (m[u.model] ?? Tokens()) + u.value
                byAgent[s.agent] = (byAgent[s.agent] ?? Tokens()) + u.value
            }
        }
        func rank(_ d: [String: Tokens]) -> [Metric] {
            d.map { Metric(id: $0.key, tokens: $0.value) }.sorted { $0.tokens.total > $1.tokens.total }
        }
        folders = rank(f)
        models = rank(m)
    }
}
