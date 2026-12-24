import SwiftUI

enum Ink {
    static func color(_ dark: Int, _ light: Int) -> Color {
        Color(
            nsColor: NSColor(name: nil) { appearance in
                let v = appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
                return NSColor(
                    srgbRed: CGFloat((v >> 16) & 255) / 255, green: CGFloat((v >> 8) & 255) / 255,
                    blue: CGFloat(v & 255) / 255, alpha: 1)
            })
    }
    static let base = color(0x18191B, 0xFFFFFF)
    static let side = color(0x1C1D20, 0xF7F8FB)
    static let rail = color(0x151619, 0xEFF1F5)
    static let border = color(0x343539, 0xDEE1E7)
    static let field = color(0x26272B, 0xF0F2F6)
    static let accent = color(0x94AEFF, 0x365FCF)
    static let muted = color(0xA6A9B3, 0x606573)
    static let selection = color(0x2B3346, 0xE4EBFF)
    static let green = color(0x73DAB1, 0x167556)
    static let warm = color(0xFFB562, 0xA85607)
}
extension Agent {
    var tint: Color {
        switch self {
        case .codex: return Ink.accent
        case .claude: return Ink.color(0xF3A17E, 0xB4522A)
        case .opencode: return Ink.color(0xB3A1FF, 0x6A48CD)
        }
    }
    var symbol: String {
        switch self {
        case .codex: return "terminal"
        case .claude: return "asterisk"
        case .opencode: return "cube"
        }
    }
}
struct Mark: View {
    var agent: Agent
    var size: CGFloat = 22
    var body: some View {
        Image(systemName: agent.symbol).font(.system(size: size * 0.62, weight: .semibold)).foregroundStyle(agent.tint)
            .frame(width: size, height: size).background(
                agent.tint.opacity(0.12), in: RoundedRectangle(cornerRadius: size * 0.27)
            )
            .accessibilityLabel(agent.title)
    }
}
struct Rule: View {
    var vertical = false
    var body: some View {
        Rectangle().fill(Ink.border).frame(width: vertical ? 1 : nil, height: vertical ? nil : 1)
    }
}
struct SmallButton: View {
    let icon: String
    let hint: String
    var selected = false
    var action: () -> Void
    @LocalState private var over = false
    var body: some View {
        Button(action: action) {
            Image(systemName: icon).font(.system(size: 14, weight: .medium))
                .foregroundStyle(selected ? Ink.accent : over ? Color.primary : Ink.muted)
                .frame(width: 28, height: 27).background(
                    selected ? Ink.selection : over ? Ink.field : Color.clear, in: RoundedRectangle(cornerRadius: 6)
                )
                .contentShape(Rectangle())
        }.buttonStyle(.plain).onHover { over = $0 }.help(hint).accessibilityLabel(hint)
    }
}
struct GaugeBar: View {
    let value: Double?
    var height: CGFloat = 6
    var body: some View {
        GeometryReader { geo in
            let pct = max(0, min(1, value ?? 0))
            ZStack(alignment: .leading) {
                Capsule().fill(Ink.border)
                if pct > 0 {
                    Capsule().fill(pct >= 0.9 ? Ink.warm : Ink.accent).frame(width: max(height, geo.size.width * pct))
                }
            }
        }.frame(height: height)
    }
}
struct QuotaRow: View {
    let title: String
    let limit: Limit?
    var body: some View {
        let current = limit?.valid == true ? limit : nil
        VStack(spacing: 7) {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(title).fontWeight(.medium)
                if let current {
                    Text("\(current.reset.dayLabel) \(current.reset.clock) 초기화").font(.system(size: 10.5))
                        .foregroundStyle(Ink.muted)
                }
                Spacer(minLength: 0)
                Text(current?.label ?? (limit == nil ? "정보 없음" : "갱신 대기")).font(
                    .system(size: current == nil ? 11 : 13, weight: .semibold)
                ).monospacedDigit()
                    .foregroundStyle(current == nil ? Ink.muted : Color.primary)
            }
            GaugeBar(value: current.map { $0.percent / 100 })
        }.help(
            limit.map { "마지막 기록  \($0.observed.dayLabel) \($0.observed.clock)  ·  \($0.label)" }
                ?? "CLI 기록에 한도 데이터가 없습니다.")
    }
}
struct Bars: View {
    let stats: Stats
    let output: Bool
    @LocalState private var hover: Int?
    func amount(_ t: Tokens) -> Int { output ? t.output : t.total }
    var body: some View {
        let peak = max(1, stats.bars.map(amount).max() ?? 1)
        VStack(spacing: 6) {
            ZStack(alignment: .topLeading) {
                VStack(spacing: 0) {
                    ForEach(0..<3, id: \.self) { _ in
                        Rule().opacity(0.65)
                        Spacer()
                    }
                    Rule()
                }
                GeometryReader { geo in
                    let step = geo.size.width / CGFloat(stats.bars.count)
                    HStack(alignment: .bottom, spacing: 0) {
                        ForEach(stats.bars.indices, id: \.self) { i in
                            let value = amount(stats.bars[i])
                            let h = CGFloat(value) / CGFloat(peak) * geo.size.height
                            VStack(spacing: 0) {
                                Spacer(minLength: 0)
                                RoundedRectangle(cornerRadius: min(step * 0.32, 3))
                                    .fill(
                                        value == 0
                                            ? Ink.border
                                            : Ink.accent.opacity(hover == i || i == stats.bars.count - 1 ? 1 : 0.77)
                                    )
                                    .frame(width: min(step - 2, 22), height: max(value == 0 ? 1 : 3, h))
                            }.frame(width: step, height: geo.size.height).contentShape(Rectangle())
                                .onHover { inside in if inside { hover = i } else if hover == i { hover = nil } }
                                .help("\(stats.days[i].dayLabel)  ·  \(value.formatted()) 토큰")
                        }
                    }
                }
            }.frame(height: 82)
            HStack {
                Text(stats.days[0].dayLabel)
                Spacer()
                if let i = hover, stats.bars.indices.contains(i) {
                    Text("\(stats.days[i].dayLabel)  ·  \(amount(stats.bars[i]).formatted())").foregroundStyle(
                        Ink.accent)
                } else {
                    Text("최대 \((stats.bars.map(amount).max() ?? 0).compact)")
                }
                Spacer()
                Text("오늘")
            }.font(.system(size: 11)).monospacedDigit().foregroundStyle(Ink.muted)
        }
    }
}
struct UsageView: View {
    @EnvironmentObject var store: Store
    @LocalState private var tab = 0
    @LocalState private var output = false
    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("사용량").font(.system(size: 14, weight: .semibold))
                Spacer()
                Menu {
                    ForEach(Agent.allCases) { a in Button(a.title) { store.limitAgent = a } }
                } label: {
                    HStack(spacing: 5) {
                        Mark(agent: store.limitAgent, size: 18)
                        Text(store.limitAgent.title)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            }.frame(height: 47)
            VStack(spacing: 16) {
                QuotaRow(title: "5시간 한도", limit: store.quota.short)
                QuotaRow(title: "주간 한도", limit: store.quota.week)
            }
            if store.limitAgent == .claude {
                Text(store.usageStatus.isEmpty ? "대화 중 즉시 반영 · 1분마다 조회" : store.usageStatus)
                    .font(.system(size: 11)).foregroundStyle(store.usageStatus.contains("실패") ? Ink.warm : Ink.muted)
                    .padding(.top, 9)
            }
            Rule().padding(.vertical, 17)
            HStack {
                Menu {
                    Button("전체 토큰") { output = false }
                    Button("출력 토큰") { output = true }
                } label: {
                    HStack(spacing: 4) {
                        Text(output ? "출력 토큰" : "전체 토큰").fontWeight(.semibold)
                        Image(systemName: "chevron.down").font(.caption2)
                    }
                }.menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
                Spacer()
                ForEach([7, 30], id: \.self) { d in
                    Button("\(d)일") { store.days = d }.buttonStyle(.plain)
                        .foregroundStyle(store.days == d ? Ink.accent : Ink.muted).font(
                            .system(size: 11, weight: .medium)
                        )
                        .padding(.horizontal, 7).padding(.vertical, 4).background(
                            store.days == d ? Ink.selection : Color.clear, in: RoundedRectangle(cornerRadius: 5))
                }
            }
            let t = store.stats.total
            HStack(alignment: .firstTextBaseline, spacing: 7) {
                Text((output ? t.output : t.total).compact).font(.system(size: 27, weight: .semibold, design: .rounded))
                    .help((output ? t.output : t.total).formatted())
                Spacer()
                Text(store.agent?.title ?? "모든 에이전트").foregroundStyle(Ink.muted).font(.caption)
            }.padding(.top, 4)
            Bars(stats: store.stats, output: output).padding(.vertical, 12)
            HStack {
                Text("입력").foregroundStyle(Ink.muted)
                Text(t.input.compact).help(t.input.formatted())
                Spacer()
                Text("출력").foregroundStyle(Ink.muted)
                Text(t.output.compact).help(t.output.formatted())
            }.font(.system(size: 12)).monospacedDigit()
            Rule().padding(.vertical, 16)
            Picker("집계 기준", selection: $tab) {
                Text("컨텍스트 ≈").tag(0)
                Text("폴더").tag(1)
                Text("모델").tag(2)
            }.labelsHidden().pickerStyle(.segmented).controlSize(.small).frame(maxWidth: .infinity, alignment: .leading)
            ScrollView {
                LazyVStack(spacing: 0) {
                    if tab == 0 { contexts } else { breakdown }
                }.padding(.vertical, 8)
            }.frame(maxHeight: .infinity)
            Rule()
            Text("이 Mac의 기록 기준 · 캐시 입력 포함").font(.system(size: 11)).foregroundStyle(Ink.muted).padding(.vertical, 12)
                .help("하위 에이전트의 기록도 포함합니다. 실제 청구량은 서비스에 따라 다릅니다.")
        }.padding(.horizontal, 17).frame(width: 274).background(Ink.side)
    }
    @ViewBuilder var contexts: some View {
        let sessions = store.snapshot.sessions.filter {
            !$0.subagent && $0.context != nil && (store.agent == nil || store.agent == $0.agent)
        }
        if sessions.isEmpty {
            Text("세션별 컨텍스트 정보가 없습니다.").foregroundStyle(Ink.muted).font(.caption).padding(.vertical)
        } else {
            ForEach(sessions.prefix(16)) { s in
                let value = s.context ?? 0
                Button {
                    store.select(s.id)
                } label: {
                    VStack(spacing: 7) {
                        HStack {
                            Text(s.name).lineLimit(1)
                            Spacer(minLength: 5)
                            Text("\(Int((value*100).rounded()))%").foregroundStyle(value >= 0.9 ? Ink.warm : Ink.muted)
                        }
                        GaugeBar(value: value, height: 5)
                    }.padding(.vertical, 9).contentShape(Rectangle())
                }.buttonStyle(.plain).help("\(s.name)\n마지막 요청의 토큰 수 ÷ 모델 컨텍스트 크기 (추정)")
            }
        }
    }
    @ViewBuilder var breakdown: some View {
        let entries = tab == 1 ? store.stats.folders : store.stats.models
        if entries.isEmpty { Text("선택한 기간에 기록이 없습니다.").font(.caption).foregroundStyle(Ink.muted).padding(.vertical) }
        ForEach(entries) { m in
            HStack {
                Text(m.id.isEmpty ? "미상" : tab == 1 ? m.id.folderName : m.id).lineLimit(1).truncationMode(.middle)
                Spacer()
                Text((output ? m.tokens.output : m.tokens.total).compact).monospacedDigit()
            }.padding(.vertical, 9).help(
                "\(m.id)\n입력 \(m.tokens.input.formatted()) · 출력 \(m.tokens.output.formatted())")
            Rule()
        }
    }
}
typealias LocalState<Value> = SwiftUI.State<Value>
