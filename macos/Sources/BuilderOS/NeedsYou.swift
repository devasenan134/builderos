import BuilderCore
import SwiftUI

/// The one list of things that wait for the owner, with the answer a click away.
struct NeedsYouCard: View {
    @Environment(AppModel.self) private var model
    @Binding var editing: Editing?

    var body: some View {
        let needs = model.state.needs ?? []
        Card {
            CardHeader(title: "Needs you", subtitle: needs.isEmpty ? "" : "\(needs.count)")
            if needs.isEmpty { EmptyLine(text: model.lastLoaded == nil ? "Waiting for the server." : "Nothing needs you right now.") }
            ForEach(needs) { n in
                if n != needs.first { Rectangle().fill(Theme.line).frame(height: 1) }
                NeedRow(need: n, editing: $editing)
            }
        }
    }
}

private struct NeedRow: View {
    @Environment(AppModel.self) private var model
    let need: Need
    @Binding var editing: Editing?
    @State private var replying = false
    @State private var text = ""
    @State private var busy = false
    @State private var problem: String?
    @FocusState private var focused: Bool

    private var task: TaskItem? { need.task.flatMap { id in model.state.tasks.first { $0.id == id } } }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 12) {
                mark
                VStack(alignment: .leading, spacing: 2) {
                    Text(need.title).font(.system(size: 13, weight: .medium)).lineLimit(2)
                    Text(need.detail).font(.system(size: 12)).foregroundStyle(need.kind == "late" || need.level == .problem ? color : Theme.muted)
                }
                .contentShape(Rectangle())
                .onTapGesture { if let task { editing = .task(task, defaults: TaskDraft()) } }
                Spacer(minLength: 12)
                if let task { actions(task) }
            }
            if replying { replyBox }
            if let problem { Text(problem).font(.system(size: 12)).foregroundStyle(Theme.red) }
        }
        .padding(.vertical, 12)
        .disabled(busy)
    }

    private var color: Color { need.level == .problem ? Theme.red : Theme.amber }

    @ViewBuilder private var mark: some View {
        if let agent = model.state.agents.first(where: { $0.id == need.agent }) {
            PixelAvatar(name: agent.name, color: Theme.department(agent.departments.first), size: 30)
        } else {
            Image(systemName: need.kind == "broken" ? "wrench.adjustable" : "calendar")
                .font(.system(size: 13)).foregroundStyle(color)
                .frame(width: 30, height: 30)
                .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
        }
    }

    @ViewBuilder private func actions(_ task: TaskItem) -> some View {
        if need.agent != nil {
            Button("Reply") { replying.toggle(); focused = replying }.buttonStyle(GhostButtonStyle())
        } else {
            Button("Done") { run { try await $0.setStatus(task.id, .done) } }.buttonStyle(GhostButtonStyle())
        }
        Menu("Later") {
            Button("Tomorrow") { later(task, 1) }
            Button("In 3 days") { later(task, 3) }
            Button("Next week") { later(task, 7) }
        }
        .menuStyle(.button).buttonStyle(GhostButtonStyle()).menuIndicator(.hidden).fixedSize()
        .help("Hide this until then")
    }

    private var replyBox: some View {
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Your answer", text: $text, axis: .vertical)
                .textFieldStyle(.plain).font(.system(size: 13)).lineLimit(1...6).focused($focused)
                .padding(.horizontal, 12).padding(.vertical, 8)
                .background(Theme.bg, in: RoundedRectangle(cornerRadius: 9, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(Theme.lineStrong))
            Button("Send") { let answer = text; run { try await $0.reply(need.task!, answer) } }
                .buttonStyle(PrimaryButtonStyle()).keyboardShortcut(.return, modifiers: .command)
                .disabled(text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        .padding(.leading, 42)
    }

    private func later(_ task: TaskItem, _ days: Int) {
        let day = AppModel.dayFormatter.string(from: Calendar.current.date(byAdding: .day, value: days, to: Date())!)
        run { try await $0.snooze(task.id, until: day) }
    }

    private func run(_ work: @escaping (APIClient) async throws -> Void) {
        busy = true
        Task {
            problem = await model.perform(work)
            busy = false
            if problem == nil { replying = false; text = "" }
        }
    }
}
