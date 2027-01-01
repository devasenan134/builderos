import BuilderCore
import SwiftUI

struct GoalsView: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: Editing?

    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 20) {
            HStack(alignment: .bottom) {
                PageTitle(title: "Goals", subtitle: "Progress counts the finished tasks linked to each goal")
                Spacer()
                Button { editing = .goal(nil, defaults: GoalDraft()) } label: { Label("New goal", systemImage: "plus") }
                    .buttonStyle(PrimaryButtonStyle())
            }
            PackedColumns(minWidth: 320, spacing: 16) {
                ForEach(s.departments) { d in
                    let goals = s.goals.filter { $0.department == d.id && $0.status != .dropped }
                    DepartmentCard(department: d) {
                        HStack {
                            Text("\(goals.count) goal\(goals.count == 1 ? "" : "s")").font(.system(size: 12)).foregroundStyle(Theme.faint)
                            Spacer()
                            Button { editing = .goal(nil, defaults: GoalDraft(department: d.id)) } label: {
                                Image(systemName: "plus").font(.system(size: 11, weight: .semibold))
                            }
                            .buttonStyle(GhostButtonStyle())
                        }
                        .padding(.bottom, 6)
                        if goals.isEmpty { EmptyLine(text: "No goals yet") }
                        ForEach(goals) { g in GoalRow(goal: g).onTapGesture { editing = .goal(g, defaults: GoalDraft()) } }
                    }
                }
            }
        }
    }
}

struct OrgView: View {
    @Environment(AppModel.self) private var model
    @Binding var page: Page
    @AppStorage("filter.department") private var boardDepartment = ""

    var body: some View {
        let s = model.state
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Agents", subtitle: "Who does what, and where they run")
            PackedColumns(minWidth: 320, spacing: 16) {
                ForEach(s.departments) { d in
                    let projects = s.projects.filter { $0.department == d.id }
                    let open = s.tasks.filter { $0.department == d.id && $0.status != .done }.count
                    DepartmentCard(department: d) {
                        ForEach(d.agents.compactMap { s.agent($0) }) { a in
                            HStack(spacing: 12) {
                                PixelAvatar(name: a.name, color: Theme.department(d.id), size: 42)
                                VStack(alignment: .leading, spacing: 2) {
                                    HStack(spacing: 6) {
                                        Text(a.name).font(.system(size: 14, weight: .medium))
                                        Pill(text: a.platform == "orca" ? "Orca" : "Hermes")
                                        LiveBadge(state: model.live.state(of: a.id))
                                    }
                                    Text(a.machines).font(.system(size: 12)).foregroundStyle(Theme.muted)
                                }
                                Spacer()
                            }
                            .padding(.vertical, 6)
                        }
                        Text(d.owns.joined(separator: " · ")).font(.system(size: 12)).foregroundStyle(Theme.faint)
                            .padding(.vertical, 8)
                        if !projects.isEmpty {
                            Text("Projects").font(.system(size: 12, weight: .medium)).foregroundStyle(Theme.muted).padding(.top, 8)
                            ForEach(projects) { ProjectRow(project: $0) }
                        }
                        Button { boardDepartment = d.id; page = .board } label: {
                            Text("\(open) open task\(open == 1 ? "" : "s") →").font(.system(size: 12))
                        }
                        .buttonStyle(.plain).foregroundStyle(Theme.accent).padding(.top, 8)
                    }
                }
            }
        }
    }
}

struct DepartmentCard<Content: View>: View {
    let department: Department
    @ViewBuilder var content: Content
    var body: some View {
        let c = Theme.department(department.id)
        Card {
            HStack(spacing: 10) {
                RoundedRectangle(cornerRadius: 3).fill(c).frame(width: 12, height: 12)   // the same block as on the map
                Text(department.name).font(.system(size: 17, weight: .regular))
                Spacer()
            }
            .padding(.bottom, 14)
            content
        }
    }
}

/// Cards of different heights in equal columns; each goes where there is most room.
struct PackedColumns: Layout {
    let minWidth: CGFloat
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? minWidth
        return CGSize(width: width, height: arrange(width, subviews).height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let a = arrange(bounds.width, subviews)
        for (view, p) in zip(subviews, a.points) {
            view.place(at: CGPoint(x: bounds.minX + p.x, y: bounds.minY + p.y), proposal: .init(width: a.column, height: nil))
        }
    }

    private func arrange(_ width: CGFloat, _ subviews: Subviews) -> (points: [CGPoint], column: CGFloat, height: CGFloat) {
        let n = max(1, Int((width + spacing) / (minWidth + spacing)))
        let column = (width - spacing * CGFloat(n - 1)) / CGFloat(n)
        var heights = Array(repeating: CGFloat(0), count: n)
        let points = subviews.map { view in
            let c = heights.indices.min { heights[$0] < heights[$1] }!
            let p = CGPoint(x: CGFloat(c) * (column + spacing), y: heights[c])
            heights[c] += view.sizeThatFits(.init(width: column, height: nil)).height + spacing
            return p
        }
        return (points, column, max(0, (heights.max() ?? 0) - spacing))
    }
}
