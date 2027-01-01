import Foundation

/// The derived views shown on Home. `today` and `now` are passed in so tests are exact.
public enum Insights {
    public static func isOverdue(_ t: TaskItem, today: String) -> Bool {
        guard let due = t.due, !due.isEmpty, t.status != .done else { return false }
        return due < today
    }

    public static func moving(_ s: OrgState) -> [Project] {
        s.projects.filter { ($0.days ?? .max) <= 14 }.sorted { ($0.days ?? 0) < ($1.days ?? 0) }
    }

    public static func stalled(_ s: OrgState) -> [Project] {
        s.projects.filter { guard let d = $0.days else { return false }; return d > 14 && d <= 60 }
            .sorted { ($0.days ?? 0) < ($1.days ?? 0) }
    }

    public struct Progress: Equatable, Sendable {
        public let done: Int
        public let total: Int
        public var fraction: Double { total == 0 ? 0 : Double(done) / Double(total) }
    }

    public static func progress(of goal: Goal, in s: OrgState) -> Progress {
        let linked = s.tasks.filter { $0.goal == goal.id }
        return Progress(done: linked.filter { $0.status == .done }.count, total: linked.count)
    }

    public static func doneSince(_ s: OrgState, cutoff: Date) -> Int {
        s.tasks.filter { t in
            guard let d = t.done.flatMap(parseISO) else { return false }
            return d >= cutoff
        }.count
    }

    /// Board column order: undone by due date; done by most recently finished, capped.
    public static func column(_ status: TaskStatus, _ tasks: [TaskItem], doneLimit: Int = 20) -> [TaskItem] {
        let items = tasks.filter { $0.status == status }
        if status == .done {
            return Array(items.sorted { ($0.done ?? $0.updated ?? "") > ($1.done ?? $1.updated ?? "") }.prefix(doneLimit))
        }
        return items.sorted { ($0.due ?? "9999") < ($1.due ?? "9999") }
    }

    public static func parseISO(_ s: String) -> Date? {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f.date(from: s)
    }

    public static func relative(_ iso: String?, now: Date) -> String {
        guard let iso, let d = parseISO(iso) else { return "" }
        let s = now.timeIntervalSince(d)
        if s < 90 { return "just now" }
        if s < 3600 { return "\(Int(s / 60))m ago" }
        if s < 86400 { return "\(Int(s / 3600))h ago" }
        return "\(Int(s / 86400))d ago"
    }
}
