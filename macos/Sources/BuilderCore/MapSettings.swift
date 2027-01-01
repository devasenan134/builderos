import Foundation

/// How the map behaves and what it shows. Kept on each device. Same rules as MapSettings.kt on Android.
public struct MapSettings: Codable, Equatable, Sendable {
    /// What one type of block weighs. Mass pushes neighbours away and resists being pulled by links;
    /// gravity draws the block towards the middle.
    public struct Weight: Codable, Equatable, Sendable {
        public var mass: Double, gravity: Double
        public init(_ mass: Double, _ gravity: Double) { self.mass = mass; self.gravity = gravity }
    }

    public static let massRange = 0.0...20, gravityRange = 0.0...3
    public static let pullRange = 0.0...3, repelRange = 0.0...3, linkRange = 0.0...2, lengthRange = 0.4...2.5

    /// For everything at once; 1 is normal.
    public var pull = 1.0, repel = 1.0, link = 1.0, length = 1.0
    private var weights: [String: Weight] = [:]
    /// Node ids: "department:career", "agent:scout".
    public var hidden: Set<String> = []

    public init() {}

    /// Heaviest first: departments hold the middle, and tasks are light enough to drift to the edge.
    public static func standard(_ k: MapNode.Kind) -> Weight {
        switch k {
        case .core: Weight(20, 1)
        case .department: Weight(10, 1.3)
        case .agent: Weight(5, 1)
        case .goal: Weight(4, 0.9)
        case .project: Weight(3, 0.8)
        case .task: Weight(1, 0.6)
        }
    }

    public subscript(k: MapNode.Kind) -> Weight {
        get { weights[k.rawValue] ?? Self.standard(k) }
        set { weights[k.rawValue] = newValue == Self.standard(k) ? nil : newValue }
    }

    public var forcesAreStandard: Bool { var s = MapSettings(); s.hidden = hidden; return s == self }
    public mutating func resetForces() { let h = hidden; self = MapSettings(); hidden = h }

    /// An agent is off the map when it is hidden itself, or when every department it works in is.
    public func hides(agent id: String, in s: OrgState) -> Bool {
        if hidden.contains("agent:\(id)") { return true }
        let homes = s.departments.filter { $0.agents.contains(id) }
        return id != s.coordinator && !homes.isEmpty && homes.allSatisfy { hidden.contains("department:\($0.id)") }
    }
}
