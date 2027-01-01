import Foundation

/// A session an agent is in right now, as reported by reporter/live.py on each machine.
public struct LiveSession: Codable, Hashable, Sendable {
    public enum State: String, Codable, Sendable {
        case working, waiting, ready
        /// A state this version doesn't know still means the agent is there.
        public init(from decoder: Decoder) throws {
            self = State(rawValue: try decoder.singleValueContainer().decode(String.self)) ?? .ready
        }
    }
    /// nil for a coding session that belongs to no agent, only to a project.
    public let agent: String?
    public let project: String?
    public let state: State
    public let permanent: Bool
    public let app: String
    public let machine: String
    /// When the current turn began, in seconds since 1970.
    public let since: Int?

    public init(agent: String?, project: String? = nil, state: State, permanent: Bool = false, app: String = "hermes",
                machine: String = "mac", since: Int? = nil) {
        self.agent = agent; self.project = project; self.state = state; self.permanent = permanent
        self.app = app; self.machine = machine; self.since = since
    }

    public var machineName: String { machine == "mac" ? "MacBook" : machine.capitalized }
    public var appName: String { app == "claude" ? "Claude Code" : app.capitalized }
}

/// The coordinator's last round over every agent, machine and service, from reporter/watch.py.
public struct Health: Codable, Equatable, Sendable {
    public enum Level: String, Codable, Sendable { case ok, attention, problem }
    public struct Issue: Codable, Hashable, Sendable {
        public let key: String
        public let level: Level
        public let text: String
        public let agent: String?
    }
    public let at: Int
    public let level: Level
    public let issues: [Issue]

    public init(at: Int, level: Level, issues: [Issue] = []) { self.at = at; self.level = level; self.issues = issues }

    /// The task an issue is about, when it is about one ("due:t-20270101-ab12").
    public static func task(_ i: Issue) -> String? {
        i.key.split(separator: ":").last.map(String.init).flatMap { $0.hasPrefix("t-") ? $0 : nil }
    }
}

public struct LiveReport: Codable, Equatable, Sendable {
    public var sessions: [LiveSession]
    public var machines: [String]
    /// nil when there has been no recent round.
    public var health: Health?
    public init(sessions: [LiveSession] = [], machines: [String] = [], health: Health? = nil) {
        self.sessions = sessions; self.machines = machines; self.health = health
    }

    public var working: [LiveSession] { sessions.filter { $0.state == .working } }

    public func state(of agent: String) -> LiveSession.State? {
        let mine = sessions.filter { $0.agent == agent }
        return [.working, .waiting, .ready].first { s in mine.contains { $0.state == s } }
    }
}

/// Which links glow. Working links carry moving light; standing-by links have a steady, faint glow.
public struct LiveGlow: Equatable, Sendable {
    public struct Flow: Hashable, Sendable {
        public let from: Int, to: Int
    }
    public private(set) var working: [Flow] = []
    public private(set) var ready: [Flow] = []
    /// Agent and project blocks where work is happening.
    public private(set) var busy: Set<Int> = []

    public init() {}

    public init(_ report: LiveReport, on g: MapGraph) {
        let index = Dictionary(uniqueKeysWithValues: g.nodes.enumerated().map { ($1.id, $0) })
        let joined = Set(g.links)
        var hot = Set<Flow>(), warm = Set<Flow>()
        func flow(_ a: Int?, _ b: Int?) -> Flow? {
            guard let a, let b, joined.contains(.init(a: a, b: b)) || joined.contains(.init(a: b, b: a)) else { return nil }
            return Flow(from: a, to: b)
        }
        for s in report.sessions {
            let agent = s.agent.flatMap { index["agent:\($0)"] }
            guard s.state == .working else {
                // Standing by: every department the agent serves.
                if let agent { for l in g.links where l.a == agent && g.nodes[l.b].kind == .department { warm.insert(Flow(from: agent, to: l.b)) } }
                continue
            }
            let project = s.project.flatMap { index["project:\($0)"] }
            // Light runs agent → department → project, and to the agent's tasks in progress.
            let home = (project ?? agent).flatMap { index["department:\(g.nodes[$0].department)"] }
            for f in [flow(agent, home), flow(home, project)] { if let f { hot.insert(f) } }
            if let agent {
                busy.insert(agent)
                for l in g.links where l.b == agent && g.nodes[l.a].status == .doing { hot.insert(Flow(from: agent, to: l.a)) }
            }
            if let project { busy.insert(project) }
        }
        let order: (Flow, Flow) -> Bool = { ($0.from, $0.to) < ($1.from, $1.to) }
        working = hot.sorted(by: order)
        ready = warm.subtracting(hot).sorted(by: order)
    }
}
