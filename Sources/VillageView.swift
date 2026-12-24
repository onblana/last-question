import SwiftUI

private enum VillageArt {
    static let birds = frames("Postbird", columns: 3)
    static let otters = frames("Otter", columns: 3)
    static let walk = frames("Walk", columns: 4)
    static let rest = frames("Rest", columns: 2, rows: 1)
    private static let meadow = frames("Meadow", columns: 4)
    private static let postOffice = frames("PostMeadow", columns: 4)
    private static let watermill = frames("Watermill", columns: 4)
    private static let observatory = frames("Observatory", columns: 4)

    static func background(for agent: Agent) -> [Image] {
        let scene: [Image]
        switch agent {
        case .codex: scene = postOffice
        case .claude: scene = watermill
        case .opencode: scene = observatory
        }
        return scene.count == 8 ? scene : meadow
    }

    private static func frames(_ name: String, columns: Int, rows: Int = 2) -> [Image] {
        guard let url = Bundle.main.url(forResource: name, withExtension: "png"),
            let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let sheet = CGImageSourceCreateImageAtIndex(source, 0, nil)
        else { return [] }
        let w = sheet.width / columns
        let h = sheet.height / rows
        return (0..<(rows * columns)).compactMap { index in
            let region = CGRect(x: index % columns * w, y: index / columns * h, width: w, height: h)
            guard let frame = sheet.cropping(to: region) else { return nil }
            return Image(decorative: frame, scale: 1)
        }
    }
}

struct VillageBar: View {
    @EnvironmentObject var store: Store
    var body: some View {
        let groups = Village.groups(
            sessions: store.snapshot.sessions, jobs: store.conversations,
            visible: Array(store.slots.prefix(store.panels)), now: Date())
        if !groups.isEmpty {
            Rule()
            GeometryReader { proxy in
                let width = proxy.size.width
                let columns = max(1, min(groups.count, Int(width / (store.panels == 4 ? 280 : 340))))
                let minimum = (width - CGFloat(columns - 1)) / CGFloat(columns)
                ScrollViewReader { scroll in
                    ScrollView(.horizontal) {
                        HStack(spacing: 1) {
                            ForEach(groups) { group in
                                VillageScene(group: group, compact: store.panels == 4, minimum: minimum)
                            }
                        }
                    }
                    .background(Ink.border)
                    .scrollIndicators(.hidden)
                    .onChange(of: store.slots[store.focus], initial: true) { _, id in
                        if !id.isEmpty { scroll.scrollTo(id) }
                    }
                }
            }.frame(height: store.panels == 4 ? 110 : 148)
        }
    }
}

private struct VillageScene: View {
    @EnvironmentObject var store: Store
    @Environment(\.colorScheme) var scheme
    let group: Village
    let compact: Bool
    let minimum: CGFloat
    private func width(_ resident: Resident) -> CGFloat {
        resident.child ? (compact ? 58 : 64) : (compact ? 94 : 108)
    }

    var body: some View {
        let residents = group.procession
        let gap: CGFloat = compact ? 4 : 7
        let occupied = residents.reduce(-gap) { $0 + width($1) + gap }
        // 이름표와 이동 공간을 각각 확보해 이웃이 쉬는 자리를 침범하지 않는다.
        let space = max(compact ? 28 : 42, (minimum - occupied - 20) / CGFloat(max(1, residents.count)))
        let routeWidth = min(compact ? 112 : 164, space)
        HStack(alignment: .bottom, spacing: gap) {
            ForEach(residents, id: \.motionID) { resident in
                WalkingResident(
                    resident: resident, compact: compact,
                    labelWidth: width(resident), routeWidth: routeWidth,
                    selected: store.slots[store.focus] == resident.id)
            }
        }
        .padding(.horizontal, 10)
        .padding(.bottom, compact ? 2 : 5)
        .frame(minWidth: minimum, maxHeight: .infinity, alignment: .bottom)
        .overlay(alignment: .top) {
            HStack(spacing: 5) {
                Image(systemName: "folder.fill").font(.system(size: 10))
                Text(group.id.folderName).lineLimit(1).truncationMode(.middle)
            }
            .font(.system(size: compact ? 11 : 12, weight: .bold, design: .rounded))
            .foregroundStyle(Color(red: 0.30, green: 0.17, blue: 0.10))
            .padding(.horizontal, 12).padding(.vertical, compact ? 2 : 4)
            .background(
                LinearGradient(
                    colors: [
                        Color(red: 1, green: 0.95, blue: 0.77),
                        Color(red: 1, green: 0.82, blue: 0.55),
                    ], startPoint: .top, endPoint: .bottom),
                in: RoundedRectangle(cornerRadius: 7)
            )
            .overlay(
                RoundedRectangle(cornerRadius: 7).strokeBorder(
                    Color(red: 0.41, green: 0.23, blue: 0.13), lineWidth: 1.5)
            )
            .shadow(color: .black.opacity(0.25), radius: 1, y: 1)
            .frame(maxWidth: max(0, min(minimum - 20, 260)))
            .padding(.top, compact ? 4 : 7)
            .help(group.id)
        }
        .background {
            GeometryReader { proxy in
                let margin = max(0, (proxy.size.width - occupied - CGFloat(residents.count) * routeWidth) / 2)
                let bands = backgrounds(residents, routeWidth: routeWidth, gap: gap, margin: margin)
                HStack(spacing: 0) {
                    ForEach(bands.indices, id: \.self) { index in
                        let band = bands[index]
                        landscape(band.agent, width: band.width, height: proxy.size.height)
                    }
                }
            }
        }
    }

    // 같은 폴더에서 서로 다른 에이전트가 만나면 이동 구간 사이에서만 배경을 나눈다.
    private func backgrounds(_ residents: [Resident], routeWidth: CGFloat, gap: CGFloat, margin: CGFloat)
        -> [(agent: Agent, width: CGFloat)]
    {
        var bands: [(agent: Agent, width: CGFloat)] = []
        for (index, resident) in residents.enumerated() {
            let leading = index == 0 ? margin : gap / 2
            let trailing = index == residents.count - 1 ? margin : gap / 2
            let span = leading + width(resident) + routeWidth + trailing
            if bands.last?.agent == resident.agent {
                bands[bands.count - 1].width += span
            } else {
                bands.append((resident.agent, span))
            }
        }
        return bands
    }

    @ViewBuilder private func landscape(_ agent: Agent, width: CGFloat, height: CGFloat) -> some View {
        let frames = VillageArt.background(for: agent)
        if frames.count == 8 {
            // 양쪽 건물은 원래 비율에 가깝게 두고 가운데 풍경을 늘린다.
            let edge = min(width * 0.32, height * 0.75)
            let offset = scheme == .dark ? 4 : 0
            HStack(spacing: 0) {
                ForEach(0..<4) { i in
                    frames[offset + i].resizable().interpolation(.high)
                        .frame(width: i == 0 || i == 3 ? edge : width / 2 - edge)
                }
            }
        }
    }
}

private struct WalkingResident: View {
    let resident: Resident
    let compact: Bool
    let labelWidth: CGFloat
    let routeWidth: CGFloat
    let selected: Bool
    @Environment(\.accessibilityReduceMotion) var reduceMotion
    @LocalState private var hovered = false
    @LocalState private var clock = VillageWalk.Clock()

    var body: some View {
        let running = resident.activity == .working && !reduceMotion && !hovered
        let route = VillageWalk(space: routeWidth, compact: compact, id: resident.motionID)
        TimelineView(.animation(minimumInterval: 1.0 / 24, paused: !running)) { context in
            let time = clock.time(at: context.date)
            let step = route.step(at: time, activity: resident.activity)
            ResidentButton(
                resident: resident, size: compact ? 68 : 96, selected: selected,
                step: step, hammerDown: Int(time * 4) % 2 == 1, hovered: hovered
            )
            .id(resident.id)
            .frame(width: labelWidth)
            .onHover { hovered = $0 }
            .offset(x: step.x)
        }
        .frame(width: labelWidth + routeWidth)
        .onChange(of: running, initial: true) { _, active in
            clock.update(running: active, now: Date())
        }
    }
}

private struct ResidentButton: View {
    @EnvironmentObject var store: Store
    let resident: Resident
    let size: CGFloat
    let selected: Bool
    let step: VillageWalk.Step
    let hammerDown: Bool
    let hovered: Bool

    private var statusColor: Color {
        switch resident.activity {
        case .working: return Color(red: 0.39, green: 0.96, blue: 0.71)
        case .waiting: return .yellow
        case .error: return .red
        case .done: return .cyan
        case .stopped: return .orange
        case .idle: return .white.opacity(0.7)
        }
    }
    private var description: String {
        let role = resident.child ? "하위 세션" : "메인 세션"
        return "\(resident.agent.title) · \(role) · \(resident.activity.rawValue)\n\(resident.name)"
    }
    var body: some View {
        let side = size * resident.scale
        let rise = step.lift * side * (resident.agent == .claude ? 0.028 : 0.044)
        Button {
            if let id = resident.target { store.select(id) }
        } label: {
            VStack(spacing: 0) {
                sprite.frame(width: side, height: side)
                    .scaleEffect(x: step.left && resident.activity != .error ? -1 : 1, y: 1)
                    .offset(y: -rise)
                    .background(alignment: .bottom) {
                        Ellipse().fill(.black.opacity(0.28)).frame(width: side * 0.66, height: side * 0.10)
                            .blur(radius: 1).offset(y: -side * 0.022)
                    }
                HStack(spacing: 4) {
                    Circle().fill(statusColor).frame(width: 6, height: 6)
                    if !resident.child {
                        Text(resident.agent == .claude ? "Claude" : resident.agent.title)
                    }
                    Text(resident.activity.rawValue)
                }
                .lineLimit(1)
                .font(.system(size: size < 80 ? 9 : 10, weight: .semibold, design: .rounded))
                .foregroundStyle(.white)
                .padding(.horizontal, 7).frame(height: size < 80 ? 15 : 18)
                .background(Color(red: 0.12, green: 0.10, blue: 0.16).opacity(0.88), in: Capsule())
                .overlay(Capsule().strokeBorder(selected || hovered ? Color.yellow.opacity(0.9) : .clear))
            }.contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(description)
        .help(description + (resident.target != resident.id && resident.target != nil ? "\n클릭하면 연결된 대화로 이동합니다." : ""))
    }

    @ViewBuilder private var sprite: some View {
        let frames = resident.agent == .codex ? VillageArt.birds : VillageArt.otters
        if resident.agent == .opencode || frames.count != 6 {
            Image(systemName: "sparkle").resizable().scaledToFit().foregroundStyle(.yellow)
                .padding(size * resident.scale * 0.16).shadow(color: .orange, radius: 4)
        } else if [.idle, .done, .stopped].contains(resident.activity), VillageArt.rest.count == 2 {
            VillageArt.rest[resident.agent == .codex ? 0 : 1].resizable().interpolation(.high).scaledToFit()
        } else if step.walking && resident.agent == .claude && VillageArt.walk.count == 8 {
            // 수달의 발 위치에 맞춰 걷는 그림의 중심을 맞춘다.
            let adjustment: [CGFloat] = [-0.055, -0.01, 0.01, 0.028]
            VillageArt.walk[step.frame].resizable().interpolation(.high).scaledToFit()
                .offset(x: adjustment[step.frame] * size * resident.scale)
        } else {
            frames[pose].resizable().interpolation(.high).scaledToFit()
        }
    }
    private var pose: Int {
        switch resident.activity {
        case .idle, .stopped: return 0
        case .working:
            if resident.agent == .claude { return hammerDown ? 2 : 1 }
            return step.walking ? 1 + step.frame % 2 : 0
        case .waiting: return 3
        case .done: return 4
        case .error: return 5
        }
    }
}
