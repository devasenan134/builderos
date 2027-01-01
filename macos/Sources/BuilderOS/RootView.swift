import BuilderCore
import SwiftUI

enum Page: String, CaseIterable, Identifiable {
    case map, home, activity, board, goals, org, settings
    /// Settings sits apart, at the foot of the sidebar.
    static let main: [Page] = [.map, .home, .activity, .board, .goals, .org]
    var id: String { rawValue }
    var title: String { self == .org ? "Agents" : self == .home ? "Today" : rawValue.capitalized }
    var icon: String {
        switch self {
        case .map: "point.3.connected.trianglepath.dotted"
        case .home: "sun.max"
        case .activity: "clock"
        case .board: "square.grid.3x2"
        case .goals: "target"
        case .org: "person.2"
        case .settings: "gearshape"
        }
    }
}

/// Which editor sheet is open.
enum Editing: Identifiable {
    case task(TaskItem?, defaults: TaskDraft)
    case goal(Goal?, defaults: GoalDraft)
    var id: String {
        switch self {
        case .task(let t, _): "t:" + (t?.id ?? "new")
        case .goal(let g, _): "g:" + (g?.id ?? "new")
        }
    }
}

struct RootView: View {
    @Environment(AppModel.self) private var model
    @Environment(Updater.self) private var updater
    @State private var page: Page = .map
    @State private var editing: Editing?

    var body: some View {
        HStack(spacing: 0) {
            sidebar
            Divider().overlay(Theme.line)
            Group {
                if page == .map {
                    VStack(spacing: 0) { topBar; MapView(editing: $editing, page: $page) }
                } else {
                    ScrollView {
                        Group {
                            switch page {
                            case .map: EmptyView()
                            case .home: HomeView(editing: $editing, page: $page)
                            case .activity: ActivityView(editing: $editing)
                            case .board: BoardView(editing: $editing)
                            case .goals: GoalsView(editing: $editing)
                            case .org: OrgView(page: $page)
                            case .settings: SettingsPage()
                            }
                        }
                        .padding(.horizontal, 28).padding(.top, 12).padding(.bottom, 32)
                        .frame(maxWidth: 1400, alignment: .leading)
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .safeAreaInset(edge: .top, spacing: 0) { topBar.background(GlassBar()) }
                }
            }
            .background(Backdrop())
        }
        .ignoresSafeArea(edges: .top)   // the hidden title bar would leave an unlit strip
        .background(Theme.bg)
        .foregroundStyle(Theme.text)
        .preferredColorScheme(.dark)
        .sheet(item: $editing) { e in
            switch e {
            case .task(let t, let d): TaskEditor(task: t, draft: t.map(TaskDraft.init) ?? d)
            case .goal(let g, let d): GoalEditor(goal: g, draft: g.map(GoalDraft.init) ?? d)
            }
        }
        .onAppear { model.start() }
        .task { await updater.check() }
    }

    private var sidebar: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 10) {
                Image(systemName: "hammer.fill").font(.system(size: 14)).foregroundStyle(Theme.muted).frame(width: 18)
                Text("BuilderOS").font(.system(size: 15, weight: .semibold))
            }
            .padding(.horizontal, 12).padding(.top, 44).padding(.bottom, 20)

            ForEach(Page.main) { p in
                navItem(p)
                .keyboardShortcut(KeyEquivalent(Character("\(Page.main.firstIndex(of: p)! + 1)")), modifiers: .command)
            }

            Spacer()
            navItem(.settings).keyboardShortcut(",", modifiers: .command)
            .padding(.bottom, 14)
        }
        .padding(.horizontal, 10)
        .frame(width: 220)
        .background(Theme.sidebar)
    }

    private func navItem(_ p: Page) -> some View {
        let on = page == p
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { page = p } label: {
            HStack(spacing: 10) {
                Image(systemName: p.icon).frame(width: 18)
                Text(p.title)
                Spacer()
                if p == .board {
                    let n = model.state.tasks.filter { $0.status != .done }.count
                    if n > 0 { Text("\(n)").font(.system(size: 11)).monospacedDigit().foregroundStyle(Theme.faint) }
                }
                if p == .home, let n = model.state.needs?.count, n > 0 {
                    Text("\(n)").font(.system(size: 11, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.amber)
                        .accessibilityLabel("\(n) need you")
                }
                if p == .settings, updater.hasUpdate { Dot(color: Theme.accent, size: 7).accessibilityLabel("Update available") }
            }
            .font(.system(size: 13, weight: on ? .medium : .regular))
            .foregroundStyle(on ? Theme.text : Theme.muted)
            .padding(.horizontal, 12).frame(height: 34)
            .background { if on { shape.fill(Theme.cardRaised).overlay(shape.strokeBorder(Theme.line)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
    }

    private var topBar: some View {
        HStack(spacing: 12) {
            if page == .map { Text("Map").font(.system(size: 15, weight: .medium)) }
            Spacer()
            if let e = model.error {
                Label(e, systemImage: "exclamationmark.triangle.fill")
                    .font(.system(size: 12)).foregroundStyle(Theme.amber).lineLimit(1)
            } else if let t = model.lastLoaded {
                TimelineView(.periodic(from: .now, by: 30)) { ctx in
                    Text("Synced \(Insights.relative(ISO8601DateFormatter().string(from: t), now: ctx.date))")
                        .font(.system(size: 12)).foregroundStyle(Theme.faint)
                }
            }
            Button { Task { await model.refresh() } } label: { Image(systemName: "arrow.clockwise") }
                .buttonStyle(GhostButtonStyle()).help("Refresh (⌘R)").keyboardShortcut("r")
            Button { editing = .task(nil, defaults: TaskDraft(owner: model.state.me.id)) } label: { Label("New task", systemImage: "plus") }
                .buttonStyle(PrimaryButtonStyle()).keyboardShortcut("n")
        }
        .padding(.horizontal, 28).frame(height: 52)
    }
}
