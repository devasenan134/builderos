import Foundation

public enum TaskStatus: String, Codable, CaseIterable, Sendable {
    case todo, doing, blocked, done
    public var label: String {
        switch self { case .todo: "To do"; case .doing: "Doing"; case .blocked: "Blocked"; case .done: "Done" }
    }
}

public enum GoalStatus: String, Codable, CaseIterable, Sendable {
    case active, done, dropped
    public var label: String { rawValue.capitalized }
}

public struct Department: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let agents: [String]
    public let owns: [String]
}

public struct Agent: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let platform: String
    public let machines: String
    public let departments: [String]
    public let owns: [String]
    public let workspace: String
}

public struct Project: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public let title: String
    public let department: String
    public let status: String
    public let next: String
    public let path: String
    public let lastCommit: String?
    public let days: Int?

    enum CodingKeys: String, CodingKey {
        case id, title, department, status, next, path, days
        case lastCommit = "last_commit"
    }

    public var hasNextStep: Bool { !next.isEmpty && next != "—" && next != "-" }
}

public struct Goal: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var status: GoalStatus
    public var department: String?
    public var target: String?
    public var notes: String?
    public var created: String?
    public var updated: String?
    public var updatedBy: String?

    enum CodingKeys: String, CodingKey {
        case id, title, status, department, target, notes, created, updated
        case updatedBy = "updated_by"
    }
}

public struct TaskItem: Codable, Identifiable, Hashable, Sendable {
    public let id: String
    public var title: String
    public var status: TaskStatus
    public var department: String?
    public var project: String?
    public var owner: String?
    public var goal: String?
    public var due: String?
    public var notes: String?
    public var created: String?
    public var updated: String?
    public var updatedBy: String?
    public var done: String?

    enum CodingKeys: String, CodingKey {
        case id, title, status, department, project, owner, goal, due, notes, created, updated, done
        case updatedBy = "updated_by"
    }
}

public struct Owner: Codable, Hashable, Sendable {
    public let id: String
    public let name: String
    public init(id: String, name: String) { self.id = id; self.name = name }
}

public struct OrgState: Codable, Sendable {
    public var departments: [Department]
    public var agents: [Agent]
    public var projects: [Project]
    public var goals: [Goal]
    public var tasks: [TaskItem]
    /// The agent that looks after all the others; it sits at the centre of the map.
    public var coordinator: String?
    /// The person all of this is for, from ORG.md.
    public var owner: Owner?
    /// What waits for the owner, most urgent first. nil from a server older than 0.7.
    public var needs: [Need]?
    /// What everyone did in the last week, newest first. nil from a server older than 0.9.
    public var activity: [Activity]?

    public init(departments: [Department] = [], agents: [Agent] = [], projects: [Project] = [],
                goals: [Goal] = [], tasks: [TaskItem] = [], coordinator: String? = nil) {
        self.coordinator = coordinator
        self.departments = departments
        self.agents = agents
        self.projects = projects
        self.goals = goals
        self.tasks = tasks
    }

    public func department(_ id: String?) -> Department? { departments.first { $0.id == id } }
    public func agent(_ id: String?) -> Agent? { agents.first { $0.id == id } }
    public func project(_ id: String?) -> Project? { projects.first { $0.id == id } }
    public func goal(_ id: String?) -> Goal? { goals.first { $0.id == id } }

    public func ownerName(_ id: String?) -> String {
        guard let id, !id.isEmpty else { return "Unassigned" }
        return id == me.id ? me.name : (agent(id)?.name ?? id)
    }

    public var me: Owner { owner ?? Owner(id: "you", name: "You") }
}

/// Fields a client may send when creating or editing. `nil` leaves a field alone on PATCH;
/// an empty string clears it.
/// One thing that waits for the owner, worked out by the server.
public struct Need: Codable, Hashable, Identifiable, Sendable {
    public let key: String
    /// broken, waiting, blocked, late, due or stale.
    public let kind: String
    public let level: Health.Level
    public let title: String
    public let detail: String
    public let task: String?
    public let agent: String?
    public var id: String { key }
}

public struct TaskDraft: Codable, Equatable, Sendable {
    public var title: String
    public var status: TaskStatus
    public var department: String
    public var project: String
    public var owner: String
    public var goal: String
    public var due: String
    public var notes: String

    public init(title: String = "", status: TaskStatus = .todo, department: String = "", project: String = "",
                owner: String = "", goal: String = "", due: String = "", notes: String = "") {
        self.title = title; self.status = status; self.department = department; self.project = project
        self.owner = owner; self.goal = goal; self.due = due; self.notes = notes
    }

    public init(_ t: TaskItem) {
        self.init(title: t.title, status: t.status, department: t.department ?? "", project: t.project ?? "",
                  owner: t.owner ?? "", goal: t.goal ?? "", due: t.due ?? "", notes: t.notes ?? "")
    }
}

public struct GoalDraft: Codable, Equatable, Sendable {
    public var title: String
    public var status: GoalStatus
    public var department: String
    public var target: String
    public var notes: String

    public init(title: String = "", status: GoalStatus = .active, department: String = "", target: String = "",
                notes: String = "") {
        self.title = title; self.status = status; self.department = department; self.target = target; self.notes = notes
    }

    public init(_ g: Goal) {
        self.init(title: g.title, status: g.status, department: g.department ?? "", target: g.target ?? "",
                  notes: g.notes ?? "")
    }
}
