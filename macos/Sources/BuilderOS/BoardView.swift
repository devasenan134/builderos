import BuilderCore
import SwiftUI

struct BoardView: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: Editing?
    @AppStorage("filter.department") private var department = ""
    @AppStorage("filter.project") private var project = ""
    @AppStorage("filter.owner") private var owner = ""

    var body: some View {
        let s = model.state
        let shown = s.tasks.filter {
            (department.isEmpty || $0.department == department) && (project.isEmpty || $0.project == project)
                && (owner.isEmpty || $0.owner == owner)
        }
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Board", subtitle: "Drag a card to change its status. Agents see it in their next session")
            HStack(spacing: 10) {
                FilterMenu(label: "Department", value: $department, options: s.departments.map { ($0.id, $0.name) })
                FilterMenu(label: "Project", value: $project, options: s.projects.map { ($0.id, $0.title) })
                FilterMenu(label: "Owner", value: $owner, options: [(s.me.id, s.me.name)] + s.agents.map { ($0.id, $0.name) })
                if !(department + project + owner).isEmpty {
                    Button("Clear") { department = ""; project = ""; owner = "" }.buttonStyle(GhostButtonStyle())
                }
            }
            HStack(alignment: .top, spacing: 14) {
                ForEach(TaskStatus.allCases, id: \.self) { status in
                    Column(status: status, tasks: Insights.column(status, shown), editing: $editing)
                }
            }
        }
    }
}

private struct Column: View {
    @Environment(AppModel.self) private var model
    let status: TaskStatus
    let tasks: [TaskItem]
    @Binding var editing: Editing?
    @State private var targeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Dot(color: status.color, size: 7)
                Text(status.label).font(.system(size: 12, weight: .semibold)).foregroundStyle(Theme.muted)
                Spacer()
                Text("\(tasks.count)").font(.system(size: 12)).foregroundStyle(Theme.faint)
            }
            .padding(.horizontal, 4).padding(.bottom, 4)
            ForEach(tasks) { t in
                BoardCard(task: t)
                    .draggable(t.id)
                    .onTapGesture { editing = .task(t, defaults: TaskDraft()) }
            }
            if tasks.isEmpty { EmptyLine(text: "Nothing here").padding(.horizontal, 4) }
        }
        .padding(12)
        .frame(maxWidth: .infinity, minHeight: 320, alignment: .top)
        .background(targeted ? Theme.cardRaised : Theme.card.opacity(0.6), in: RoundedRectangle(cornerRadius: Theme.radius, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: Theme.radius, style: .continuous)
            .strokeBorder(targeted ? status.color.opacity(0.6) : Theme.line))
        .dropDestination(for: String.self) { ids, _ in
            for id in ids { model.move(id, to: status) }
            return !ids.isEmpty
        } isTargeted: { targeted = $0 }
    }
}

private struct BoardCard: View {
    @Environment(AppModel.self) private var model
    let task: TaskItem
    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 8) {
            Text(task.title).font(.system(size: 13)).fixedSize(horizontal: false, vertical: true)
            FlowTags {
                if let d = s.department(task.department) { Pill(text: d.name, color: Theme.department(d.id), filled: true) }
                if let p = s.project(task.project) { Pill(text: p.title) }
                if let due = task.due {
                    Pill(text: Dates.short(due, today: model.today), color: Insights.isOverdue(task, today: model.today) ? Theme.amber : Theme.muted)
                }
            }
            HStack(spacing: 6) {
                PixelAvatar(name: s.ownerName(task.owner), color: Theme.department(task.department))
                Text(s.ownerName(task.owner)).font(.system(size: 11)).foregroundStyle(Theme.muted)
                Spacer()
                if let u = task.updated { Text(Insights.relative(u, now: Date())).font(.system(size: 11)).foregroundStyle(Theme.faint) }
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.cardRaised, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.line))
        .contentShape(Rectangle())
    }
}

/// Wrapping row of tags.
struct FlowTags<Content: View>: View {
    @ViewBuilder var content: Content
    var body: some View { FlowLayout(spacing: 5) { content } }
}

struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(proposal.width ?? .infinity, subviews).size
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        for (i, p) in arrange(bounds.width, subviews).points.enumerated() {
            subviews[i].place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .unspecified)
        }
    }
    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (size: CGSize, points: [CGPoint]) {
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        var points: [CGPoint] = []
        for v in subviews {
            let s = v.sizeThatFits(.unspecified)
            if x > 0 && x + s.width > width { x = 0; y += row + spacing; row = 0 }
            points.append(CGPoint(x: x, y: y))
            x += s.width + spacing; row = max(row, s.height); maxX = max(maxX, x)
        }
        return (CGSize(width: maxX, height: y + row), points)
    }
}

struct FilterMenu: View {
    let label: String
    @Binding var value: String
    let options: [(String, String)]
    var body: some View {
        Menu {
            Button("All") { value = "" }
            Divider()
            ForEach(options, id: \.0) { id, name in Button(name) { value = id } }
        } label: {
            HStack(spacing: 6) {
                Text(options.first { $0.0 == value }?.1 ?? label)
                Image(systemName: "chevron.down").font(.system(size: 9, weight: .semibold))
            }
            .font(.system(size: 13, weight: .medium))
            .foregroundStyle(value.isEmpty ? Theme.muted : Theme.text)
            .padding(.horizontal, 12).frame(height: 32)
            .background(value.isEmpty ? Color.clear : Theme.cardRaised, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineStrong))
        }
        .menuStyle(.button).buttonStyle(.plain).fixedSize()
    }
}
