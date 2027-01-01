import BuilderCore
import SwiftUI

/// The coordinator's report, beside the map: what needs the owner, then how every agent is doing.
struct CorePanel: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: Editing?
    let close: () -> Void

    var body: some View {
        let s = model.state, health = model.live.health
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text(s.ownerName(s.coordinator)).font(.system(size: 22, weight: .light))
                    Spacer()
                    Button(action: close) { Image(systemName: "xmark") }.buttonStyle(.plain).foregroundStyle(Theme.muted)
                        .keyboardShortcut(.cancelAction).accessibilityLabel("Close")
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Dot(color: CoreLook.color(health?.level), size: 8)
                        Text(verdict(health)).font(.system(size: 14, weight: .medium))
                    }
                    TimelineView(.periodic(from: .now, by: 30)) { ctx in
                        Text(checked(health, ctx.date)).font(.system(size: 11)).foregroundStyle(Theme.muted).padding(.leading, 16)
                    }
                }
                if let issues = health?.issues, !issues.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        heading("Needs you")
                        ForEach(issues.sorted { $0.level == .problem && $1.level != .problem }, id: \.key) { row($0) }
                    }
                }
                VStack(alignment: .leading, spacing: 10) {
                    heading("Agents")
                    ForEach(s.agents.filter { $0.id != s.coordinator && !$0.departments.contains("personal") }) { a in
                        HStack(spacing: 11) {
                            PixelAvatar(name: a.name, color: Theme.department(a.departments.first), size: 32)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(a.name).font(.system(size: 13, weight: .medium))
                                Text(work(a, s)).font(.system(size: 11)).foregroundStyle(Theme.muted).lineLimit(1)
                            }
                            Spacer(minLength: 0)
                            if let state = model.live.state(of: a.id) { LiveBadge(state: state) } else { Pill(text: "Not seen", color: Theme.amber) }
                        }
                    }
                }
            }
            .padding(20)
        }
        .frame(width: 330)
        .background(Theme.sidebar)
        .overlay(alignment: .leading) { Rectangle().fill(Theme.line).frame(width: 1) }
    }

    private func heading(_ s: String) -> some View { Text(s).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted) }

    private func verdict(_ h: Health?) -> String {
        switch h?.level {
        case .ok: "All is well"
        case .attention: h!.issues.count == 1 ? "One thing needs you" : "\(h!.issues.count) things need you"
        case .problem: "Something is broken"
        case nil: "No recent check"
        }
    }

    private func checked(_ h: Health?, _ now: Date) -> String {
        guard let h else { return "The last round is missing or too old" }
        let m = max(0, Int(now.timeIntervalSince1970) - h.at) / 60
        return m < 1 ? "Checked just now" : "Checked \(m) min ago"
    }

    /// What an agent has on its plate, from its tasks.
    private func work(_ a: Agent, _ s: OrgState) -> String {
        let mine = s.tasks.filter { $0.owner == a.id && $0.status != .done }
        if let t = mine.first(where: { $0.status == .doing }) { return t.title }
        return mine.isEmpty ? "No open tasks" : mine.count == 1 ? "1 open task" : "\(mine.count) open tasks"
    }

    @ViewBuilder private func row(_ i: Health.Issue) -> some View {
        let task = Health.task(i).flatMap { id in model.state.tasks.first { $0.id == id } }
        let line = HStack(alignment: .top, spacing: 9) {
            Dot(color: CoreLook.color(i.level), size: 7).padding(.top, 5)
            Text(i.text).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 0)
        }
        .padding(.vertical, 6)
        if let task { line.clickableRow().onTapGesture { editing = .task(task, defaults: TaskDraft()) } } else { line }
    }
}
