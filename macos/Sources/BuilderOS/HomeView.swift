import BuilderCore
import SwiftUI

struct HomeView: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: Editing?
    @Binding var page: Page

    var body: some View {
        let s = model.state
        let open = s.tasks.filter { $0.status != .done }
        let goals = s.goals.filter { $0.status == .active }
        let moving = Insights.moving(s)
        let stalled = Insights.stalled(s)

        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: Date().formatted(.dateTime.weekday(.wide).month(.wide).day()))

            NeedsYouCard(editing: $editing)

            HStack(spacing: 12) {
                StatTile(value: open.count, label: "Open tasks")
                StatTile(value: open.filter { $0.status == .blocked }.count, label: "Blocked")
                StatTile(value: Insights.doneSince(s, cutoff: Date().addingTimeInterval(-7 * 86400)), label: "Done this week")
                StatTile(value: goals.count, label: "Active goals")
                StatTile(value: moving.count, label: "Projects moving")
            }

            LazyVGrid(columns: [GridItem(.adaptive(minimum: 420), spacing: 16, alignment: .top)], spacing: 16) {
                ActivityCard(editing: $editing, page: $page)
                Card {
                    CardHeader(title: "Goals", subtitle: "\(goals.count) active")
                    if goals.isEmpty { EmptyLine(text: "No goals yet. Add one per department on Goals.") }
                    ForEach(goals) { g in
                        GoalRow(goal: g).onTapGesture { editing = .goal(g, defaults: GoalDraft()) }
                    }
                }
                Card {
                    CardHeader(title: "Moving", subtitle: "commits in the last 2 weeks")
                    if moving.isEmpty { EmptyLine(text: "No recent commits.") }
                    ForEach(moving) { ProjectRow(project: $0) }
                }
                Card {
                    CardHeader(title: "Stalled", subtitle: "2–8 weeks quiet")
                    if stalled.isEmpty { EmptyLine(text: "Nothing stalled.") }
                    ForEach(stalled) { ProjectRow(project: $0) }
                }
            }
        }
    }
}

struct StatTile: View {
    let value: Int
    let label: String
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 12)).foregroundStyle(Theme.muted)
            Text("\(value)").font(.system(size: 28, weight: .light)).monospacedDigit()
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .glass(radius: 16)
    }
}

struct TaskRow: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var body: some View {
        let s = model.state
        HStack(spacing: 10) {
            Dot(color: Theme.department(task.department))
            Text(task.title).lineLimit(1)
            Spacer(minLength: 8)
            if task.status == .blocked { Pill(text: "Blocked", color: Theme.red) }
            else if task.status == .doing { Pill(text: "Doing", color: Theme.accent) }
            if Insights.isOverdue(task, today: model.today) { Pill(text: "Due \(Dates.short(task.due ?? "", today: model.today))", color: Theme.amber) }
            else if let due = task.due { Pill(text: Dates.short(due, today: model.today)) }
            if let p = s.project(task.project) { Pill(text: p.title) }
            if task.owner != s.me.id { Text(s.ownerName(task.owner)).font(.system(size: 12)).foregroundStyle(Theme.faint) }
        }
        .font(.system(size: 13))
        .padding(.vertical, 8)
        .clickableRow()
    }
}

struct GoalRow: View {
    @Environment(AppModel.self) private var model
    let goal: Goal
    var body: some View {
        let p = Insights.progress(of: goal, in: model.state)
        VStack(alignment: .leading, spacing: 7) {
            HStack {
                Text((goal.status == .done ? "✓ " : "") + goal.title).font(.system(size: 13)).lineLimit(1)
                Spacer()
                Text("\(p.done)/\(p.total)" + (goal.target.map { " · \($0)" } ?? ""))
                    .font(.system(size: 12)).foregroundStyle(Theme.faint)
            }
            ProgressBar(fraction: p.fraction, color: Theme.department(goal.department))
        }
        .padding(.vertical, 8)
        .clickableRow()
    }
}

struct ProgressBar: View {
    let fraction: Double
    let color: Color
    var body: some View {
        GeometryReader { g in
            ZStack(alignment: .leading) {
                Capsule().fill(Color.white.opacity(0.06))
                Capsule().fill(color).frame(width: max(0, g.size.width * fraction))
            }
        }
        .frame(height: 5)
    }
}

struct ProjectRow: View {
    let project: Project
    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Dot(color: Theme.department(project.department)).padding(.top, 5)
            VStack(alignment: .leading, spacing: 2) {
                Text(project.title).font(.system(size: 13))
                if project.hasNextStep {
                    Text("Next: \(project.next)").font(.system(size: 12)).foregroundStyle(Theme.muted).lineLimit(1)
                }
            }
            Spacer()
            if let d = project.days { Text(Dates.ago(days: d)).font(.system(size: 12)).monospacedDigit().foregroundStyle(Theme.faint) }
        }
        .padding(.vertical, 8)
    }
}
