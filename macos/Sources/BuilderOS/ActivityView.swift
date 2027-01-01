import BuilderCore
import SwiftUI

/// What every agent did, day by day, for the last week.
struct ActivityView: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: Editing?
    @State private var who: String?

    var body: some View {
        let s = model.state, all = s.activity ?? []
        let people = Feed.people(all, s)
        let days = Feed.days(all, agent: who, now: Date())
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Activity", subtitle: "What everyone did in the last 7 days")
            if !people.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        chip("Everyone", nil)
                        ForEach(people, id: \.self) { chip(s.ownerName($0), $0) }
                    }
                }
            }
            if days.isEmpty { Card { EmptyLine(text: model.lastLoaded == nil ? "Waiting for the server." : "Nothing in the last 7 days.") } }
            ForEach(days) { d in
                Card {
                    CardHeader(title: d.title, subtitle: d.summary)
                    ForEach(d.items) { a in
                        if a != d.items.first { Rectangle().fill(Theme.line).frame(height: 1) }
                        ActivityRow(item: a, editing: $editing)
                    }
                }
            }
        }
        .frame(maxWidth: 860, alignment: .leading)
    }

    private func chip(_ name: String, _ id: String?) -> some View {
        let on = who == id
        let shape = RoundedRectangle(cornerRadius: 9, style: .continuous)
        return Button { who = id } label: {
            HStack(spacing: 7) {
                if let id { PixelAvatar(name: name, color: Theme.department(model.state.agent(id)?.departments.first), size: 18) }
                Text(name).font(.system(size: 12, weight: .medium)).foregroundStyle(on ? Theme.text : Theme.muted)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background { if on { shape.fill(Theme.cardRaised).overlay(shape.strokeBorder(Theme.lineStrong)) } }
            .contentShape(Rectangle())
        }
        .buttonStyle(PressStyle())
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// The newest entries of today, on the Today page.
struct ActivityCard: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: Editing?
    @Binding var page: Page

    var body: some View {
        let today = Feed.days(model.state.activity ?? [], now: Date()).first { $0.title == "Today" }
        Card {
            CardHeader(title: "Activity", subtitle: today?.summary)
            if today == nil { EmptyLine(text: "Nothing yet today.") }
            ForEach(today?.items.prefix(5) ?? []) { ActivityRow(item: $0, editing: $editing, brief: true) }
            Button("See all") { page = .activity }.buttonStyle(GhostButtonStyle()).padding(.top, 10)
        }
    }
}

struct ActivityRow: View {
    @Environment(AppModel.self) private var model
    let item: Activity
    @Binding var editing: Editing?
    var brief = false

    var body: some View {
        let s = model.state
        let task = item.task.flatMap { id in s.tasks.first { $0.id == id } }
        let row = HStack(alignment: .top, spacing: 12) {
            mark.padding(.top, 1)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.title).font(.system(size: 13, weight: .medium)).lineLimit(brief ? 1 : 2)
                HStack(spacing: 0) {
                    if let a = item.agent { Text(s.ownerName(a) + " · ").foregroundStyle(Theme.muted) }
                    Text(item.verb).foregroundStyle(color)
                    if item.kind != "commits", let p = s.project(item.project) { Text(" · " + p.title).foregroundStyle(Theme.muted) }
                }
                .font(.system(size: 12)).lineLimit(1)
                if !brief, !item.detail.isEmpty {
                    Text(item.detail).font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(3).fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            if let at = Insights.parseISO(item.at) {
                Text(at.formatted(date: .omitted, time: .shortened)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.faint)
            }
        }
        .padding(.vertical, brief ? 8 : 11)
        if let task {
            Button { editing = .task(task, defaults: TaskDraft()) } label: { row.clickableRow() }.buttonStyle(.plain).help("Open the task")
        } else { row }
    }

    private var color: Color {
        switch item.kind { case "done": Theme.green; case "doing": Theme.accent; case "blocked": Theme.red; default: Theme.muted }
    }

    @ViewBuilder private var mark: some View {
        if let a = item.agent {
            PixelAvatar(name: model.state.ownerName(a), color: Theme.department(model.state.agent(a)?.departments.first), size: 28)
        } else {
            let c = Theme.department(item.department)
            Image(systemName: "chevron.left.forwardslash.chevron.right").font(.system(size: 11, weight: .medium)).foregroundStyle(c)
                .frame(width: 28, height: 28).background(c.opacity(0.14), in: RoundedRectangle(cornerRadius: 5, style: .continuous))
        }
    }
}
