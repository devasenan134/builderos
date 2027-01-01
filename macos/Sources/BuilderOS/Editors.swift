import BuilderCore
import SwiftUI

struct TaskEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let task: TaskItem?
    @State var draft: TaskDraft
    @State private var error: String?
    @State private var saving = false
    @State private var hasDue = false

    private var archiveAction: (() -> Void)? { task == nil ? nil : { archive() } }
    private var metaText: String? {
        guard let task else { return nil }
        return "\(task.id) · updated \(Insights.relative(task.updated, now: Date())) by \(model.state.ownerName(task.updatedBy))"
    }

    var body: some View {
        EditorShell(title: task == nil ? "New task" : "Edit task", error: error, saving: saving,
                    meta: metaText, onArchive: archiveAction, onSave: save) {
            titleField
            statusOwnerRow
            departmentDueRow
            projectField
            goalField
            notesField
        }
        .onAppear { hasDue = !draft.due.isEmpty }
        .onChange(of: hasDue) { _, on in
            if on && draft.due.isEmpty { draft.due = model.today }
            if !on { draft.due = "" }
        }
        .onChange(of: draft.department) { _, new in
            let s = model.state
            if let p = s.project(draft.project), !new.isEmpty, p.department != new { draft.project = "" }
            if let g = s.goal(draft.goal), !new.isEmpty, g.department != new { draft.goal = "" }
        }
    }

    private var titleField: some View {
        Field("Title") { TextField("What needs doing?", text: $draft.title).textFieldStyle(.plain).modifier(InputBox()) }
    }

    private var statusOwnerRow: some View {
        HStack(spacing: 14) {
            Field("Status") {
                Picker("", selection: $draft.status) {
                    ForEach(TaskStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                }.labelsHidden()
            }
            Field("Owner") {
                Picker("", selection: $draft.owner) {
                    Text("Unassigned").tag("")
                    Text(model.state.me.name).tag(model.state.me.id)
                    ForEach(model.state.agents) { a in Text(a.name).tag(a.id) }
                }.labelsHidden()
            }
        }
    }

    private var departmentDueRow: some View {
        HStack(spacing: 14) {
            Field("Department") {
                Picker("", selection: $draft.department) {
                    Text("—").tag("")
                    ForEach(model.state.departments) { d in Text(d.name).tag(d.id) }
                }.labelsHidden()
            }
            Field("Due") { dueControl }
        }
    }

    @ViewBuilder private var dueControl: some View {
        HStack {
            Toggle("", isOn: $hasDue).labelsHidden().toggleStyle(.switch).controlSize(.mini)
            if hasDue {
                DatePicker("", selection: dueBinding, displayedComponents: .date).labelsHidden().datePickerStyle(.field)
            } else {
                Text("No date").foregroundStyle(Theme.faint).font(.system(size: 12))
            }
        }
    }

    private var projectChoices: [Project] {
        model.state.projects.filter { draft.department.isEmpty || $0.department == draft.department }
    }

    private var goalChoices: [Goal] {
        model.state.goals.filter { $0.status == .active && (draft.department.isEmpty || $0.department == draft.department) }
    }

    private var projectField: some View {
        Field("Project") {
            Picker("", selection: $draft.project) {
                Text("—").tag("")
                ForEach(projectChoices) { p in Text(p.title).tag(p.id) }
            }.labelsHidden()
        }
    }

    private var goalField: some View {
        Field("Goal") {
            Picker("", selection: $draft.goal) {
                Text("—").tag("")
                ForEach(goalChoices) { g in Text(g.title).tag(g.id) }
            }.labelsHidden()
        }
    }

    private var notesField: some View {
        Field("Notes · Markdown, agents read and add to this") {
            TextEditor(text: $draft.notes).font(.system(size: 13, design: .monospaced)).scrollContentBackground(.hidden)
                .frame(minHeight: 150).modifier(InputBox())
        }
    }

    private var dueBinding: Binding<Date> {
        Binding(get: { AppModel.dayFormatter.date(from: draft.due) ?? Date() },
                set: { draft.due = AppModel.dayFormatter.string(from: $0) })
    }

    private func save() {
        saving = true
        Task {
            let d = draft
            let id = task?.id
            error = await model.perform { c in
                if let id { try await c.updateTask(id, d) } else { try await c.createTask(d) }
            }
            saving = false
            if error == nil { dismiss() }
        }
    }

    private func archive() {
        guard let id = task?.id else { return }
        Task {
            error = await model.perform { try await $0.archiveTask(id) }
            if error == nil { dismiss() }
        }
    }
}

struct GoalEditor: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let goal: Goal?
    @State var draft: GoalDraft
    @State private var error: String?
    @State private var saving = false

    private var archiveAction: (() -> Void)? { goal == nil ? nil : { archive() } }
    private var metaText: String? { goal.map { "\($0.id) · updated \(Insights.relative($0.updated, now: Date()))" } }

    var body: some View {
        EditorShell(title: goal == nil ? "New goal" : "Edit goal", error: error, saving: saving,
                    meta: metaText, onArchive: archiveAction, onSave: save) {
            Field("Title") { TextField("e.g. Land a first full-time role", text: $draft.title).textFieldStyle(.plain).modifier(InputBox()) }
            goalRow
            Field("Target date (YYYY-MM-DD)") { TextField("optional", text: $draft.target).textFieldStyle(.plain).modifier(InputBox()) }
            Field("Why this matters") {
                TextEditor(text: $draft.notes).font(.system(size: 13)).scrollContentBackground(.hidden)
                    .frame(minHeight: 120).modifier(InputBox())
            }
        }
    }

    private var goalRow: some View {
        HStack(spacing: 14) {
            Field("Department") {
                Picker("", selection: $draft.department) {
                    Text("—").tag("")
                    ForEach(model.state.departments) { d in Text(d.name).tag(d.id) }
                }.labelsHidden()
            }
            Field("Status") {
                Picker("", selection: $draft.status) {
                    ForEach(GoalStatus.allCases, id: \.self) { Text($0.label).tag($0) }
                }.labelsHidden()
            }
        }
    }

    private func save() {
        saving = true
        Task {
            let d = draft
            let id = goal?.id
            error = await model.perform { c in
                if let id { try await c.updateGoal(id, d) } else { try await c.createGoal(d) }
            }
            saving = false
            if error == nil { dismiss() }
        }
    }

    private func archive() {
        guard let id = goal?.id else { return }
        Task {
            error = await model.perform { try await $0.archiveGoal(id) }
            if error == nil { dismiss() }
        }
    }
}

struct EditorShell<Content: View>: View {
    @Environment(\.dismiss) private var dismiss
    let title: String
    let error: String?
    let saving: Bool
    let meta: String?
    let onArchive: (() -> Void)?
    let onSave: () -> Void
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(title).font(.system(size: 22, weight: .light))
            content
            if let error { Text(error).font(.system(size: 12)).foregroundStyle(Theme.red) }
            HStack {
                if let onArchive { Button("Archive", role: .destructive, action: onArchive).buttonStyle(GhostButtonStyle()) }
                Spacer()
                if let meta { Text(meta).font(.system(size: 11)).foregroundStyle(Theme.faint).lineLimit(1) }
                Button("Cancel") { dismiss() }.buttonStyle(GhostButtonStyle()).keyboardShortcut(.cancelAction)
                Button(saving ? "Saving…" : "Save", action: onSave).buttonStyle(PrimaryButtonStyle())
                    .keyboardShortcut(.defaultAction).disabled(saving)
            }
        }
        .padding(24)
        .frame(width: 560)
        .background(Theme.card)
        .preferredColorScheme(.dark)
    }
}

struct Field<Content: View>: View {
    let label: String
    @ViewBuilder var content: Content
    init(_ label: String, @ViewBuilder content: () -> Content) { self.label = label; self.content = content() }
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(label).font(.system(size: 11, weight: .medium)).foregroundStyle(Theme.muted)
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InputBox: ViewModifier {
    func body(content: Content) -> some View {
        content
            .font(.system(size: 13))
            .padding(.horizontal, 10).padding(.vertical, 8)
            .background(Theme.bg, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(Theme.lineStrong))
    }
}
