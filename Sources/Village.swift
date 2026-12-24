import Foundation

struct Resident: Identifiable {
    let id: String
    let motionID: String
    let agent: Agent
    let name: String
    let activity: SessionActivity
    let child: Bool
    let target: String?
    var scale: CGFloat { child ? 0.5 : 1 }
}

struct Village: Identifiable {
    let id: String
    var residents: [Resident] = []

    static func groups(
        sessions: [Session], jobs: [String: Conversation], visible: [String], now: Date
    ) -> [Village] {
        let records = Dictionary(uniqueKeysWithValues: sessions.map { ($0.id, $0) })
        let ids = sessions.map(\.id) + jobs.keys.filter { records[$0] == nil }.sorted()
        var parents = [String: String]()
        var children = [String: [String]]()
        var activities = [String: SessionActivity]()
        var background = [String]()
        for id in ids {
            let record = records[id]
            let job = jobs[id]
            if let uid = record?.parentUID ?? job?.parentUID, let agent = record?.agent ?? job?.agent {
                let parent = agent.rawValue + ":" + uid
                if !uid.isEmpty && parent != id {
                    parents[id] = parent
                    children[parent, default: []].append(id)
                }
            }
            var activity = record?.activity ?? .idle
            // 외부 CLI가 종료 기록 없이 사라져도 계속 작업 중으로 표시하지 않는다.
            let age = now.timeIntervalSince(record?.updated ?? .distantPast)
            if activity == .working && age > 300 { activity = .idle }
            if activity == .done && age > 60 { activity = .idle }
            if let job {
                if job.stopped {
                    activity = .stopped
                } else if !job.error.isEmpty {
                    activity = .error
                } else if job.running {
                    activity = .working
                } else if !job.queued.isEmpty {
                    activity = .waiting
                } else if !job.reply.isEmpty {
                    activity = .done
                }
            }
            activities[id] = activity
            if activity == .working || activity == .waiting { background.append(id) }
        }

        var groups = [Village]()
        var added = Set<String>()
        for seed in visible + background.sorted() where activities[seed] != nil && !added.contains(seed) {
            var root = seed
            var visited = Set<String>()
            while let parent = parents[root], activities[parent] != nil, visited.insert(root).inserted {
                root = parent
            }
            let path = records[root]?.cwd ?? jobs[root]?.folder ?? ""
            let folder = path.isEmpty ? (records[seed]?.cwd ?? jobs[seed]?.folder ?? "") : path
            if !groups.contains(where: { $0.id == folder }) { groups.append(Village(id: folder)) }
            guard let index = groups.firstIndex(where: { $0.id == folder }) else { continue }
            // 분기의 분기도 크기는 절반으로 유지한다. 숨겨진 보조 작업은 연결된 대화로 이동한다.
            var pending: [(String, String?)] = [(root, nil)]
            while let (id, owner) = pending.popLast() {
                guard added.insert(id).inserted, let agent = records[id]?.agent ?? jobs[id]?.agent else { continue }
                let hidden = records[id]?.subagent == true
                let target = hidden ? owner : id
                groups[index].residents.append(
                    Resident(
                        id: id, motionID: jobs[id]?.villageID ?? id, agent: agent, name: records[id]?.name ?? "새 대화",
                        activity: activities[id] ?? .idle,
                        child: hidden || parents[id] != nil, target: target))
                for child in (children[id] ?? []).sorted().reversed() { pending.append((child, target)) }
            }
        }
        return groups
    }
}

// 기록의 갱신 순서와 무관하게 하위 주민을 메인 주민 양옆에 배치한다.
extension Village {
    var procession: [Resident] {
        var result = [Resident]()
        var start = 0
        while start < residents.count {
            var end = start + 1
            while end < residents.count && residents[end].child { end += 1 }
            let children = residents[(start + 1)..<end]
            result += children.prefix(children.count / 2)
            result.append(residents[start])
            result += children.dropFirst(children.count / 2)
            start = end
        }
        return result
    }
}

struct VillageWalk {
    // 세션마다 실제로 움직인 시간만 누적해 멈춘 자리에서 다시 출발한다.
    struct Clock {
        private var elapsed: TimeInterval = 0
        private var start: Date?

        func time(at now: Date) -> TimeInterval {
            elapsed + (start.map { max(0, now.timeIntervalSince($0)) } ?? 0)
        }

        mutating func update(running: Bool, now: Date) {
            guard running != (start != nil) else { return }
            elapsed = time(at: now)
            start = running ? now : nil
        }
    }

    struct Step {
        var x: CGFloat = 0
        var left = false
        var walking = false
        var frame = 0
        var lift: CGFloat = 0
    }

    let distance: CGFloat
    private let duration: TimeInterval
    private let workTime: TimeInterval
    private let startsLeft: Bool
    private let strideTime: TimeInterval
    private let phaseOffset: Double

    init(space: CGFloat, compact: Bool, id: String) {
        // 기록을 다시 읽어도 같은 주민의 속도와 방향을 유지한다.
        let seed = id.utf8.reduce(UInt(0)) { ($0 &* 31) &+ UInt($1) }
        let speed = (compact ? 16.0 : 21.0) + Double(seed % 13)
        distance = min(compact ? 112 : 164, max(0, space))
        duration = max(1, distance / speed)
        workTime = 0.85 + Double((seed >> 4) % 9) * 0.11
        startsLeft = seed.isMultiple(of: 2)
        strideTime = 0.85 - Double(seed % 13) * 0.02
        phaseOffset = Double(seed % 7) / 7
    }

    func step(at time: TimeInterval, activity: SessionActivity) -> Step {
        let leg = duration + workTime
        let phase = (max(0, time) + duration / 2).truncatingRemainder(dividingBy: leg * 2)
        let left = (phase >= leg) != startsLeft
        let t = phase.truncatingRemainder(dividingBy: leg)
        let progress = min(t / duration, 1)
        let x = (left ? -1 : 1) * distance * (progress - 0.5)
        guard activity == .working, t < duration, distance > 0 else { return Step(x: x, left: left) }
        let stride = (time / strideTime + phaseOffset).truncatingRemainder(dividingBy: 1)
        let foot = (stride * 2).truncatingRemainder(dividingBy: 1)
        return Step(x: x, left: left, walking: true, frame: Int(stride * 4), lift: 4 * foot * (1 - foot))
    }
}
