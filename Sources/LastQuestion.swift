import SwiftUI

struct MenuTitle: View {
    @ObservedObject var store: Store
    var body: some View {
        let percent = store.quota.short.flatMap { $0.valid ? $0.percent : nil }
        let image = NSImage(size: NSSize(width: 26, height: 16), flipped: false) { bounds in
            NSColor.black.setFill()
            if let percent {
                NSColor.black.withAlphaComponent(0.32).setFill()
                NSBezierPath(roundedRect: NSRect(x: 0, y: 5, width: 26, height: 6), xRadius: 3, yRadius: 3).fill()
                NSColor.black.setFill()
                if percent > 0 {
                    NSBezierPath(
                        roundedRect: NSRect(x: 0, y: 5, width: max(2, percent * 0.26), height: 6), xRadius: 3,
                        yRadius: 3
                    ).fill()
                }
            } else {
                for i in 0...2 {
                    NSBezierPath(
                        roundedRect: NSRect(x: 3 + i * 7, y: 1, width: 4, height: 5 + i * 4), xRadius: 1.5, yRadius: 1.5
                    ).fill()
                }
            }
            return true
        }
        image.isTemplate = true
        return HStack {
            Image(nsImage: image)
            Text((percent.map { "\(Int($0.rounded()))%  " } ?? "") + (store.stats.bars.last?.total ?? 0).compact)
        }
    }
}

struct QuickPanel: View {
    @ObservedObject var store: Store
    @Environment(\.openWindow) private var open
    @AppStorage("darkMode") private var dark = true
    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Last Question").font(.headline)
                Spacer()
                Text(store.limitAgent.title).foregroundStyle(Ink.muted)
            }
            QuotaRow(title: "5시간 한도", limit: store.quota.short)
            QuotaRow(title: "주간 한도", limit: store.quota.week)
            if store.limitAgent == .claude && !store.usageStatus.isEmpty {
                Text(store.usageStatus).foregroundStyle(Ink.muted).font(.caption)
            }
            Rule()
            HStack {
                Text("오늘 · \(store.agent?.title ?? "전체")")
                Spacer()
                Text("\((store.stats.bars.last?.total ?? 0).formatted()) 토큰").fontWeight(.semibold)
            }
            Bars(stats: store.stats, output: false)
            HStack {
                Button("Last Question 열기") {
                    open(id: "main")
                    NSApp.activate(ignoringOtherApps: true)
                }
                Spacer()
                Button("종료") { NSApp.terminate(nil) }
            }
        }.padding(17).frame(width: 300).background(Ink.side).font(.system(size: 12))
            .environment(\.colorScheme, dark ? .dark : .light)
    }
}

@main struct LastQuestionApp: App {
    @StateObject private var store = Store()
    var body: some Scene {
        Window("Last Question", id: "main") {
            Workspace().environmentObject(store).onAppear { store.begin() }
        }.windowStyle(.hiddenTitleBar).defaultSize(width: 1280, height: 808).windowResizability(.contentMinSize)
            .commands {
                CommandGroup(after: .newItem) {
                    Button("새 세션") { store.newChat(store.agent ?? .codex) }.keyboardShortcut("n")
                    Button("세션 검색") {
                        store.showList = true
                        DispatchQueue.main.async { store.searchFocus.toggle() }
                    }.keyboardShortcut("k")
                    Button("세션 목록 표시 전환") { store.showList.toggle() }.keyboardShortcut("b")
                    Button("사용량 새로고침") { store.refresh(force: true) }.keyboardShortcut("r")
                }
            }
        MenuBarExtra {
            QuickPanel(store: store)
        } label: {
            MenuTitle(store: store).onAppear { store.begin() }
        }
        .menuBarExtraStyle(.window)
    }
}
