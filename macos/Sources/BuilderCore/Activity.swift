import Foundation

/// One thing somebody did, worked out by the server from the task files and the commit list.
public struct Activity: Codable, Hashable, Identifiable, Sendable {
    public let key: String
    /// done, doing, blocked, answered or commits.
    public let kind: String
    public let at: String
    /// nil for commits, which don't say which agent made them.
    public let agent: String?
    public let title: String
    public let detail: String
    public let task: String?
    public let project: String?
    public let department: String?
    public var id: String { key }

    public var verb: String {
        switch kind {
        case "done": "Finished"
        case "doing": "Working on it"
        case "blocked": "Blocked"
        case "answered": "Answered"
        case "commits": "Code"
        default: kind.capitalized
        }
    }
}

/// The feed cut into local days. Same rules as Feed in Activity.kt.
public enum Feed {
    public struct Day: Identifiable, Equatable, Sendable {
        public let id: String
        public let title: String
        public let summary: String
        public let items: [Activity]
    }

    /// Everyone who appears, in the order the org chart lists them, the owner last.
    public static func people(_ items: [Activity], _ s: OrgState) -> [String] {
        let seen = Set(items.compactMap(\.agent))
        return (s.agents.map(\.id) + [s.me.id]).filter(seen.contains)
    }

    public static func days(_ items: [Activity], agent: String? = nil, now: Date, calendar: Calendar = .current) -> [Day] {
        var order: [Date] = [], groups: [Date: [Activity]] = [:]
        for a in items where agent == nil || a.agent == agent {
            guard let at = Insights.parseISO(a.at) else { continue }
            let day = calendar.startOfDay(for: at)
            if groups[day] == nil { order.append(day) }
            groups[day, default: []].append(a)
        }
        let today = calendar.startOfDay(for: now)
        return order.sorted(by: >).map { day in
            let ago = calendar.dateComponents([.day], from: day, to: today).day ?? 0
            var style = Date.FormatStyle.dateTime.weekday(.wide).month(.abbreviated).day()
            style.timeZone = calendar.timeZone
            return Day(id: "\(Int(day.timeIntervalSince1970))", title: ago == 0 ? "Today" : ago == 1 ? "Yesterday" : day.formatted(style),
                       summary: summary(groups[day]!), items: groups[day]!)
        }
    }

    static func summary(_ items: [Activity]) -> String {
        let done = items.filter { $0.kind == "done" }.count, blocked = items.filter { $0.kind == "blocked" }.count
        return [done > 0 ? "\(done) finished" : nil, blocked > 0 ? "\(blocked) blocked" : nil].compactMap(\.self).joined(separator: " · ")
    }
}
