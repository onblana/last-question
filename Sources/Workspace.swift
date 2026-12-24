import SwiftUI

struct Rail: View {
    @EnvironmentObject var store: Store
    var body: some View {
        VStack(spacing: 12) {
            Button {
                store.filter(nil)
            } label: {
                Image(systemName: "square.grid.2x2.fill").font(.system(size: 16)).foregroundStyle(
                    store.agent == nil ? Ink.accent : Ink.muted
                )
                .frame(width: 36, height: 36).background(
                    store.agent == nil ? Ink.selection : Color.clear, in: RoundedRectangle(cornerRadius: 8))
            }.buttonStyle(.plain).help("모든 에이전트").accessibilityLabel("모든 에이전트")
            Rule().frame(width: 25)
            ForEach(Agent.allCases) { a in
                Button {
                    store.filter(a)
                } label: {
                    VStack(spacing: 5) {
                        Mark(agent: a, size: 28)
                        Text(a == .claude ? "Claude" : a.title).font(.system(size: 9, weight: .medium)).foregroundStyle(
                            store.agent == a ? a.tint : Ink.muted)
                    }.frame(width: 48).padding(.vertical, 5)
                        .overlay(
                            RoundedRectangle(cornerRadius: 10).stroke(
                                store.agent == a ? a.tint : Color.clear, lineWidth: 1.3))
                }.buttonStyle(.plain).help(a.title)
            }
            Spacer()
            SmallButton(icon: "slider.horizontal.3", hint: "CLI 연결 정보") { store.connections = true }
        }.padding(.vertical, 13).frame(width: 54).background(Ink.rail)
    }
}
struct Workspace: View {
    @EnvironmentObject var store: Store
    @AppStorage("showVillage") var showVillage = true
    @AppStorage("darkMode") var dark = true
    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Rule()
            HStack(spacing: 0) {
                Rail()
                Rule(vertical: true)
                UsageView()
                Rule(vertical: true)
                if store.showList {
                    Sessions()
                    Rule(vertical: true)
                }
                VStack(spacing: 0) {
                    HStack(spacing: 0) {
                        Pane(index: 0)
                        if store.panels >= 2 {
                            Rule(vertical: true)
                            Pane(index: 1)
                        }
                    }.frame(maxWidth: .infinity, maxHeight: .infinity)
                    if store.panels == 4 {
                        Rule()
                        HStack(spacing: 0) {
                            Pane(index: 2)
                            Rule(vertical: true)
                            Pane(index: 3)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    }
                    if showVillage {
                        VillageBar()
                    }
                }
            }
        }.font(.system(size: 12.5)).tint(Ink.accent).background(Ink.base).frame(minWidth: 1060, minHeight: 665)
            .sheet(isPresented: $store.connections) { ConnectionPanel() }
            .alert(
                "Last Question",
                isPresented: Binding(get: { !store.alert.isEmpty }, set: { if !$0 { store.alert = "" } })
            ) {
                Button("확인") { store.alert = "" }
            } message: {
                Text(store.alert)
            }
            .preferredColorScheme(dark ? .dark : .light)
            .environment(\.colorScheme, dark ? .dark : .light)
    }
    var toolbar: some View {
        HStack(spacing: 9) {
            Image(systemName: "sparkle")
                .resizable().scaledToFit().frame(width: 24, height: 24)
                .foregroundStyle(
                    RadialGradient(
                        colors: [Ink.color(0xFFFFFF, 0x86410A), Ink.color(0xFFCA7D, 0xB25B05)],
                        center: .center, startRadius: 2, endRadius: 12)
                )
                .shadow(color: dark ? Ink.warm.opacity(0.55) : .clear, radius: 3)
                .frame(width: 26, height: 26)
                .accessibilityHidden(true)
            Text("Last Question").font(.system(size: 15, weight: .semibold))
            Rule(vertical: true).frame(height: 16).padding(.horizontal, 4)
            SmallButton(icon: "sidebar.left", hint: "세션 목록 ⌘B", selected: store.showList) { store.showList.toggle() }
            SmallButton(icon: "magnifyingglass", hint: "세션 검색 ⌘K") {
                store.showList = true
                DispatchQueue.main.async { store.searchFocus.toggle() }
            }
            if !store.showList { NewSession() }
            Spacer()
            if let q = store.quota.short, q.valid {
                Text("\(store.limitAgent.title)  5시간  \(q.label)").font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Ink.accent)
            }
            Text("오늘  \((store.stats.bars.last?.total ?? 0).compact) 토큰").monospacedDigit().foregroundStyle(Ink.muted)
            Rule(vertical: true).frame(height: 16).padding(.horizontal, 4)
            HStack(spacing: 2) {
                ForEach([1, 2, 4], id: \.self) { n in
                    SmallButton(
                        icon: n == 1 ? "rectangle" : n == 2 ? "rectangle.split.2x1" : "rectangle.split.2x2",
                        hint: n == 1 ? "단일 보기" : "\(n)분할 보기", selected: store.panels == n
                    ) {
                        store.layout(n)
                        if n > 1 { store.showList = false }
                        if n == 1 { store.showList = true }
                    }
                }
            }
            Rule(vertical: true).frame(height: 16).padding(.horizontal, 4)
            SmallButton(icon: "house.fill", hint: showVillage ? "마을 접기" : "마을 펼치기", selected: showVillage) {
                showVillage.toggle()
            }
            SmallButton(icon: "arrow.clockwise", hint: "기록 새로고침 ⌘R") { store.refresh(force: true) }
            SmallButton(icon: dark ? "sun.max" : "moon", hint: dark ? "라이트 모드" : "다크 모드") { dark.toggle() }
        }.padding(.leading, 82).padding(.trailing, 13).frame(height: 45).background(Ink.rail)
    }
}
struct ConnectionPanel: View {
    @EnvironmentObject var store: Store
    @Environment(\.dismiss) var dismiss
    @LocalState var versions = [Agent: String]()
    var body: some View {
        VStack(alignment: .leading, spacing: 17) {
            HStack {
                Text("CLI 연결 정보").font(.title2.bold())
                Spacer()
                Button("완료") { dismiss() }.keyboardShortcut(.defaultAction)
            }
            ForEach(Agent.allCases) { a in
                Rule()
                HStack {
                    Mark(agent: a, size: 29)
                    VStack(alignment: .leading, spacing: 5) {
                        Text(a.title).fontWeight(.semibold)
                        Text(a.path ?? "실행 파일을 찾지 못했습니다.").font(.caption).textSelection(.enabled).foregroundStyle(
                            Ink.muted)
                        Text(versions[a] ?? (a.path == nil ? "기록만 보기" : "실행 파일 발견")).font(.caption).foregroundStyle(
                            Ink.accent)
                    }
                    Spacer()
                    Button("버전 확인") { verify(a) }.disabled(a.path == nil)
                }
            }
            Rule()
            Text("세션은 이 Mac에 저장된 기록에서 읽습니다. 메시지를 보내면 선택한 CLI가 기존 로그인과 폴더 설정을 사용합니다.").foregroundStyle(Ink.muted)
            Text("한도는 CLI가 마지막으로 보고한 값입니다. 초기화 시각이 지나면 새 기록을 기다립니다. 컨텍스트는 마지막 요청 크기 기준 추정치입니다.").foregroundStyle(
                Ink.muted)
        }.padding(24).frame(width: 510)
    }
    func verify(_ a: Agent) {
        guard let path = a.path else { return }
        versions[a] = "확인 중…"
        DispatchQueue.global().async {
            let p = Process()
            let pipe = Pipe()
            p.executableURL = URL(fileURLWithPath: path)
            p.arguments = ["--version"]
            p.standardOutput = pipe
            p.standardError = FileHandle.nullDevice
            var env = ProcessInfo.processInfo.environment
            env["PATH"] = Agent.search.joined(separator: ":")
            p.environment = env
            var result = "실행 실패 · 설치 상태와 서명을 확인하세요."
            if (try? p.run()) != nil {
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                let v = String(decoding: data, as: UTF8.self).trimmed
                if p.terminationStatus == 0 && !v.isEmpty { result = v.shortTitle }
            }
            let value = result
            DispatchQueue.main.async { versions[a] = value }
        }
    }
}
