import Foundation

/// The Map: everything in the org as blocks joined by their real links. The coordinator sits in the
/// middle, linked to every agent it looks after; the rest ends up near what it's connected to. The Android app has the same rules in MapGraph.kt.
public struct MapNode: Identifiable, Equatable, Sendable {
    public enum Kind: String, Sendable { case core, department, agent, goal, project, task }
    public let id: String
    public let kind: Kind
    /// The id of the department, agent, goal, project or task this stands for.
    public let ref: String
    public let label: String
    /// Decides the colour. An agent takes its first department's.
    public let department: String
    public let status: TaskStatus?
    /// Goals only: how much of it is finished, 0 to 1.
    public var progress: Double? = nil

    /// Half the block's side, in points at zoom 1.
    public var radius: Double {
        switch kind { case .core: 48; case .department: 27; case .agent: 16; case .goal: 11; case .project: 9; case .task: 4.5 }
    }
}

public struct MapGraph: Equatable, Sendable {
    public struct Link: Hashable, Sendable { public let a: Int, b: Int }
    public static let doneLimit = 8

    public private(set) var nodes: [MapNode] = []
    public private(set) var links: [Link] = []

    public init() {}

    /// A hidden department takes its goals, projects and tasks with it. A hidden agent's tasks stay:
    /// they belong to the department.
    public init(_ s: OrgState, _ settings: MapSettings = MapSettings()) {
        func shown(_ department: String?) -> Bool { !settings.hidden.contains("department:\(department ?? "")") }
        var index: [String: Int] = [:]
        func add(_ kind: MapNode.Kind, _ ref: String, _ label: String, _ dept: String, _ status: TaskStatus? = nil, progress: Double? = nil) {
            let id = "\(kind == .core ? "agent" : kind.rawValue):\(ref)"   // still an agent to everything else
            guard index[id] == nil else { return }
            index[id] = nodes.count
            nodes.append(MapNode(id: id, kind: kind, ref: ref, label: label, department: dept, status: status, progress: progress))
        }
        func link(_ a: String, _ b: String) {
            if let i = index[a], let j = index[b] { links.append(Link(a: i, b: j)) }
        }
        for d in s.departments where shown(d.id) { add(.department, d.id, d.name, d.id) }
        for a in s.agents where !settings.hides(agent: a.id, in: s) {
            let homes = s.departments.filter { $0.agents.contains(a.id) && shown($0.id) }
            // The coordinator belongs to no single department, so it has no department colour.
            if a.id == s.coordinator { add(.core, a.id, a.name, "") } else { add(.agent, a.id, a.name, homes.first?.id ?? "") }
            for d in homes { link("agent:\(a.id)", "department:\(d.id)") }
        }
        if let lead = s.coordinator {
            // The Personal department is private, so nobody looks after it.
            for a in s.agents where a.id != lead && !a.departments.contains("personal") { link("agent:\(lead)", "agent:\(a.id)") }
        }
        for p in s.projects where shown(p.department) {
            add(.project, p.id, p.title, p.department)
            link("project:\(p.id)", "department:\(p.department)")
        }
        for g in s.goals where g.status == .active && shown(g.department) {
            add(.goal, g.id, g.title, g.department ?? "", progress: Insights.progress(of: g, in: s).fraction)
            link("goal:\(g.id)", "department:\(g.department ?? "")")
        }
        let tasks = s.tasks.filter { shown($0.department) }
        for t in tasks.filter({ $0.status != .done }) + Insights.column(.done, tasks, doneLimit: Self.doneLimit) {
            let me = "task:\(t.id)"
            add(.task, t.id, t.title, t.department ?? "", t.status)
            let before = links.count
            link(me, "goal:\(t.goal ?? "")")
            link(me, "project:\(t.project ?? "")")
            if links.count == before { link(me, "department:\(t.department ?? "")") }
            link(me, "agent:\(t.owner ?? "")")   // The owner has most tasks, so only agents get a line
        }
    }

    /// A node and everything it touches.
    public func neighbourhood(of i: Int) -> Set<Int> {
        links.reduce(into: [i]) { set, l in
            if l.a == i { set.insert(l.b) }
            if l.b == i { set.insert(l.a) }
        }
    }

    public func matches(_ query: String) -> Set<Int> {
        let q = query.trimmingCharacters(in: .whitespaces)
        guard !q.isEmpty else { return [] }
        return Set(nodes.indices.filter { nodes[$0].label.localizedCaseInsensitiveContains(q) })
    }
}

/// A force layout: links pull, blocks push apart, and everything drifts to the middle.
/// Deterministic: the same graph always settles into the same picture.
public struct MapLayout: Equatable, Sendable {
    public struct Point: Equatable, Sendable {
        public var x, y: Double
        public init(_ x: Double, _ y: Double) { self.x = x; self.y = y }
    }

    public private(set) var graph: MapGraph
    public private(set) var at: [Point]
    private var v: [Point]
    private var degree: [Double]
    /// How much things still move: 1 when fresh, 0 at rest.
    public private(set) var heat = 1.0
    public var held: Int?
    /// Width over height of the space to fill.
    public var aspect = 1.0
    /// Size of a department's name next to its block; larger on small screens.
    public var nameScale = 1.0
    public var settings = MapSettings()

    public var settled: Bool { heat < 0.004 && held == nil }

    /// Blocks that were already on the map keep their place.
    public init(_ graph: MapGraph = MapGraph(), keeping old: MapLayout? = nil) {
        self.graph = graph
        let n = graph.nodes.count
        v = Array(repeating: Point(0, 0), count: n)
        degree = Array(repeating: 0, count: n)
        for l in graph.links { degree[l.a] += 1; degree[l.b] += 1 }
        aspect = old?.aspect ?? 1
        nameScale = old?.nameScale ?? 1
        settings = old?.settings ?? MapSettings()
        var known: [String: Point] = [:]
        if let old { for (node, p) in zip(old.graph.nodes, old.at) { known[node.id] = p } }
        let depts = graph.nodes.filter { $0.kind == .department }.map(\.ref)
        at = graph.nodes.map { node in
            if node.kind == .core { return Point(0, 0) }
            if let p = known[node.id] { return p }
            let h = Double(PixelFace.hash(node.id) % 6283) / 1000
            let home = known["department:\(node.department)"] ?? {
                guard let i = depts.firstIndex(of: node.department) else { return Point(0, 0) }
                let a = 2 * .pi * Double(i) / Double(depts.count)
                return Point(cos(a) * 150, sin(a) * 150)
            }()
            let r = node.kind == .department ? 0 : 34.0
            return Point(home.x + cos(h) * r, home.y + sin(h) * r)
        }
        if !known.isEmpty { heat = known.count == n && graph.nodes.allSatisfy { known[$0.id] != nil } ? 0.05 : 0.35 }
    }

    public mutating func warm(_ h: Double = 0.3) { heat = max(heat, h) }

    public mutating func move(_ i: Int, to p: Point) {
        guard at.indices.contains(i) else { return }
        at[i] = p
        v[i] = Point(0, 0)
    }

    public mutating func step() {
        let nodes = graph.nodes
        let weight = nodes.map { settings[$0.kind] }
        let push = weight.map { (130 + 66 * $0.mass) * settings.repel }
        for i in nodes.indices {
            for j in nodes.indices where j > i {
                var dx = at[j].x - at[i].x, dy = at[j].y - at[i].y
                if dx == 0 && dy == 0 { dx = 0.1 * Double(j - i); dy = 0.1 }
                let d2 = max(dx * dx + dy * dy, 60)
                guard d2 < 250_000 else { continue }
                let f = heat / d2
                let pi = push[i], pj = push[j]
                v[i].x -= dx * f * pj; v[i].y -= dy * f * pj
                v[j].x += dx * f * pi; v[j].y += dy * f * pi
                // Blocks never overlap.
                let gap = nodes[i].radius + nodes[j].radius + 7, d = d2.squareRoot()
                if d < gap {
                    let o = (gap - d) / d * 0.25
                    v[i].x -= dx * o; v[i].y -= dy * o
                    v[j].x += dx * o; v[j].y += dy * o
                }
            }
        }
        // Keep blocks off the department names.
        for d in nodes.indices where nodes[d].kind == .department {
            for i in nodes.indices where i != d {
                let w = Double(nodes[d].label.count) * 4.8 * nameScale + nodes[i].radius + 3
                let h = 10 * nameScale + nodes[i].radius
                let dx = at[i].x - at[d].x, dy = at[i].y - (at[d].y + nodes[d].radius + 13 * nameScale)
                let ox = w - abs(dx), oy = h - abs(dy)
                guard ox > 0, oy > 0 else { continue }
                if ox < oy { v[i].x += (dx < 0 ? -ox : ox) * 0.3 } else { v[i].y += (dy < 0 ? -oy : oy) * 0.3 }
            }
        }
        for l in graph.links {
            let a = nodes[l.a], b = nodes[l.b]
            let owner = a.kind == .task && (b.kind == .agent || b.kind == .core)
            let rest = a.kind == .core ? 150.0 : owner ? 100 : a.kind == .task ? 42 : 88
            let dx = at[l.b].x + v[l.b].x - at[l.a].x - v[l.a].x, dy = at[l.b].y + v[l.b].y - at[l.a].y - v[l.a].y
            let d = max((dx * dx + dy * dy).squareRoot(), 0.1)
            let length = rest * settings.length
            let loose = owner ? 0.25 : a.kind == .core ? 0.5 : 1
            let f = (d - length) / d * min(1, heat * loose * settings.link / min(degree[l.a], degree[l.b]))
            // The lighter end does most of the moving.
            let wa = (1 + weight[l.a].mass) * degree[l.a], wb = (1 + weight[l.b].mass) * degree[l.b]
            let share = wa / (wa + wb)
            v[l.b].x -= dx * f * share; v[l.b].y -= dy * f * share
            v[l.a].x += dx * f * (1 - share); v[l.a].y += dy * f * (1 - share)
        }
        // A gentler pull along the longer side, so the map fills the window it's in.
        let k = max(0.4, min(2.5, aspect))
        for i in nodes.indices {
            let g = 0.05 * settings.pull * weight[i].gravity * heat
            v[i].x = (v[i].x - at[i].x * g / k) * 0.6
            v[i].y = (v[i].y - at[i].y * g * k) * 0.6
            if i == held { v[i] = Point(0, 0); continue }
            // The coordinator is the one fixed point: let go of it and it returns to the middle.
            if nodes[i].kind == .core { v[i] = Point(0, 0); at[i].x *= 0.86; at[i].y *= 0.86; continue }
            at[i].x += v[i].x; at[i].y += v[i].y
        }
        heat += ((held == nil ? 0 : 0.3) - heat) * 0.028
    }

    public mutating func settle() {
        for _ in 0..<600 where !settled { step() }
    }

    /// The box around every block: (min x, min y, max x, max y).
    public var bounds: (Double, Double, Double, Double) {
        at.reduce((0, 0, 0, 0)) { (min($0.0, $1.x), min($0.1, $1.y), max($0.2, $1.x), max($0.3, $1.y)) }
    }

    /// The block under a point, with at least `reach` of room around small ones.
    public func hit(_ p: Point, reach: Double) -> Int? {
        at.indices.map { ($0, max(abs(at[$0].x - p.x), abs(at[$0].y - p.y)) - graph.nodes[$0].radius) }
            .filter { $0.1 <= reach }.min { $0.1 < $1.1 }?.0
    }
}
