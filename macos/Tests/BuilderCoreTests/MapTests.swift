import CoreGraphics
import Foundation
import Testing
@testable import BuilderCore

private func sample(tasks: Int = 3, suffix: String = "") throws -> OrgState {
    let items = (0..<tasks).map {
        #"{"id":"t-20270101-\#(String(format: "%04d", $0))","title":"Task \#($0)","status":"todo","department":"career","goal":"g1","project":"jobs"}"#
    }.joined(separator: ",")
    let json = """
    {"departments":[{"id":"engineering","name":"Engineering","agents":["hermes"],"owns":[]},
                    {"id":"career","name":"Career","agents":["scout","quill"],"owns":[]},
                    {"id":"hobbies","name":"Hobbies","agents":["hermes"],"owns":[]}],
     "agents":[{"id":"hermes","name":"Hermes","platform":"hermes","machines":"","departments":[],"owns":[],"workspace":""},
               {"id":"scout","name":"Scout","platform":"hermes","machines":"","departments":[],"owns":[],"workspace":""},
               {"id":"quill","name":"Quill","platform":"orca","machines":"","departments":[],"owns":[],"workspace":""}],
     "projects":[{"id":"jobs","title":"Job search","department":"career","status":"","next":"","path":""}],
     "goals":[{"id":"g1","title":"Land a role","status":"active","department":"career"}],
     "tasks":[\(items)\(items.isEmpty ? "" : ",")
              {"id":"t-20270101-9999","title":"Lost","status":"todo"}]}
    """
    let named = ["hermes", "scout", "quill"].reduce(json) { $0.replacingOccurrences(of: "\"\($1)\"", with: "\"\($1)\(suffix)\"") }
    return try JSONDecoder().decode(OrgState.self, from: Data(named.utf8))
}

@Test func mapHasOneBlockPerThing() throws {
    let g = MapGraph(try sample())
    #expect(g.nodes.count == 3 + 3 + 1 + 1 + 4)   // departments, agents, project, goal, tasks
    #expect(Set(g.nodes.map(\.id)).count == g.nodes.count)
}

@Test func mapLinksAreReal() throws {
    let g = MapGraph(try sample())
    func near(_ id: String) -> Set<String> {
        let i = g.nodes.firstIndex { $0.id == id }!
        return Set(g.neighbourhood(of: i).map { g.nodes[$0].id }).subtracting([id])
    }
    #expect(near("agent:hermes") == ["department:engineering", "department:hobbies"])
    #expect(near("task:t-20270101-0000") == ["goal:g1", "project:jobs"])
    #expect(near("task:t-20270101-9999").isEmpty)   // no department: on the map, but loose
}

@Test func layoutSettlesTheSameWayEveryTime() throws {
    var a = MapLayout(MapGraph(try sample(tasks: 30))), b = a
    a.settle(); b.settle()
    #expect(a.settled && a == b)
    #expect(a.at.allSatisfy { $0.x.isFinite && $0.y.isFinite && abs($0.x) < 2000 && abs($0.y) < 2000 })
}

@Test func settledBlocksDoNotOverlap() throws {
    var l = MapLayout(MapGraph(try sample(tasks: 30)))
    l.settle()
    for i in l.at.indices { for j in l.at.indices where j > i {
        #expect(hypot(l.at[i].x - l.at[j].x, l.at[i].y - l.at[j].y) > l.graph.nodes[i].radius + l.graph.nodes[j].radius - 1)
    } }
}

@Test func refreshKeepsBlocksInPlace() throws {
    var l = MapLayout(MapGraph(try sample()))
    l.settle()
    let next = MapLayout(MapGraph(try sample(tasks: 4)), keeping: l)
    let old = l.graph.nodes.firstIndex { $0.id == "goal:g1" }!, new = next.graph.nodes.firstIndex { $0.id == "goal:g1" }!
    #expect(next.at[new] == l.at[old] && !next.settled)
}

@Test func heldBlocksStayUnderTheFinger() throws {
    var l = MapLayout(MapGraph(try sample()))
    l.held = 0
    l.move(0, to: .init(300, 0))
    for _ in 0..<50 { l.step() }
    #expect(l.at[0] == .init(300, 0) && l.hit(.init(302, 1), reach: 4) == 0)
}

@Test func emptyMapDoesNotCrash() { var l = MapLayout(); l.step(); #expect(l.hit(.init(0, 0), reach: 9) == nil) }

@Test func facesAreEightByEight() {
    for f in PixelFace.faces { #expect(f.count == 8 && f.allSatisfy { $0.count == 8 }) }
    #expect(PixelFace.hash("hermes") == PixelFace.hash("hermes"))
}

@Test func versionsCompareByNumber() {
    #expect(Updates.isNewer("0.10.0", than: "0.9.1"))
    #expect(!Updates.isNewer("0.2.0", than: "0.2.0"))
    #expect(!Updates.isNewer("0.2", than: "0.2.1"))
}

@Test func checksumMustMatchAndMustExist() throws {
    let abc = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
    try Updates.verify(Data("abc".utf8), digest: abc)
    #expect(throws: Updates.Failure.checksum) { try Updates.verify(Data("abd".utf8), digest: abc) }
    #expect(throws: Updates.Failure.checksum) { try Updates.verify(Data("abc".utf8), digest: nil) }
}

@Test func decodesAGitHubRelease() throws {
    let json = #"{"tag_name":"v0.2.0","body":"notes","html_url":"https://github.com/x/y","assets":[{"name":"BuilderOS-0.2.0.apk","browser_download_url":"https://x/a","digest":null},{"name":"BuilderOS-0.2.0-mac.zip","browser_download_url":"https://x/b","digest":"sha256:00"}]}"#
    let r = try JSONDecoder().decode(GitHubRelease.self, from: Data(json.utf8))
    #expect(r.version == "0.2.0" && r.macAsset?.digest == "sha256:00")
}

@Test func biggerThingsAreMoreImportant() {
    let kinds: [MapNode.Kind] = [.department, .agent, .goal, .project, .task]
    let sizes = kinds.map { MapNode(id: "", kind: $0, ref: "", label: "", department: "", status: nil).radius }
    #expect(sizes == sizes.sorted(by: >) && Set(sizes).count == sizes.count)
}

@Test func namesTakeFreeRoomInOrder() {
    let size = CGSize(width: 60, height: 14), p = CGPoint(x: 100, y: 100)
    var placer = LabelPlacer(avoiding: [CGRect(x: 90, y: 90, width: 20, height: 20)])
    let first = placer.place(size, around: p, radius: 10)!, second = placer.place(size, around: p, radius: 10)!
    #expect(first.minY > 110 && second.maxY < 90 && !first.intersects(second))
    _ = placer.place(size, around: p, radius: 10); _ = placer.place(size, around: p, radius: 10)
    #expect(placer.place(size, around: p, radius: 10) == nil)
    #expect(placer.place(size, around: p, radius: 10, always: true) == first)
}

// MARK: settings

@Test func hidingADepartmentTakesItsContentsAndAgents() throws {
    let s = try sample()
    var m = MapSettings()
    m.hidden = ["department:career"]
    let ids = Set(MapGraph(s, m).nodes.map(\.id))
    #expect(ids == ["department:engineering", "department:hobbies", "agent:hermes", "task:t-20270101-9999"])
    // An agent with another department stays.
    m.hidden = ["department:engineering"]
    #expect(MapGraph(s, m).nodes.contains { $0.id == "agent:hermes" && $0.department == "hobbies" })
}

@Test func hidingAnAgentKeepsItsDepartmentAndTasks() throws {
    let s = try sample()
    var m = MapSettings()
    m.hidden = ["agent:scout"]
    #expect(Set(MapGraph(s).nodes.map(\.id)).subtracting(MapGraph(s, m).nodes.map(\.id)) == ["agent:scout"])
}

/// Average distance from the middle over several graphs: blocks start where their names put them, so one graph is partly luck.
private func spread(_ kind: MapNode.Kind, _ m: MapSettings) throws -> Double {
    try (0..<8).map { n in
        var l = MapLayout(MapGraph(try sample(tasks: 20, suffix: "\(n)")))
        l.settings = m
        l.settle()
        let i = l.graph.nodes.indices.filter { l.graph.nodes[$0].kind == kind }
        return i.map { hypot(l.at[$0].x, l.at[$0].y) }.reduce(0, +) / Double(i.count)
    }.reduce(0, +) / 8
}

@Test func forcesDoWhatTheyAreNamedAfter() throws {
    let normal = MapSettings()
    for kind in [MapNode.Kind.department, .task] {
        var m = normal; m.pull = 3
        #expect(try spread(kind, m) < spread(kind, normal))
        m = normal; m.repel = 3
        #expect(try spread(kind, m) > spread(kind, normal))
        m = normal; m.length = 2.5
        #expect(try spread(kind, m) > spread(kind, normal))
    }
    var heavy = normal; heavy[.task].mass = 20
    #expect(try spread(.task, heavy) > spread(.task, normal))
    var drawn = normal; drawn[.task].gravity = 3
    #expect(try spread(.task, drawn) < spread(.task, normal))
}

@Test func everySliderAtItsEndStaysOnTheMap() throws {
    let g = MapGraph(try sample(tasks: 30))
    for bits in 0..<64 {
        func end(_ b: Int, _ r: ClosedRange<Double>) -> Double { bits >> b & 1 == 0 ? r.lowerBound : r.upperBound }
        var m = MapSettings()
        m.pull = end(0, MapSettings.pullRange); m.repel = end(1, MapSettings.repelRange)
        m.link = end(2, MapSettings.linkRange); m.length = end(3, MapSettings.lengthRange)
        for k in [MapNode.Kind.core, .department, .agent, .goal, .project, .task] { m[k] = .init(end(4, MapSettings.massRange), end(5, MapSettings.gravityRange)) }
        var l = MapLayout(g)
        l.settings = m
        l.settle()
        #expect(l.settled && l.at.allSatisfy { $0.x.isFinite && abs($0.x) < 6000 && abs($0.y) < 6000 }, "\(m)")
    }
}

@Test func settingsSurviveSavingAndReset() throws {
    var m = MapSettings()
    m[.goal].mass = 12; m.repel = 2; m.hidden = ["agent:robin"]
    #expect(try JSONDecoder().decode(MapSettings.self, from: JSONEncoder().encode(m)) == m && !m.forcesAreStandard)
    m.resetForces()
    #expect(m.forcesAreStandard && m.hidden == ["agent:robin"] && m[.goal] == MapSettings.standard(.goal))
    let order: [MapNode.Kind] = [.core, .department, .agent, .goal, .project, .task]
    #expect(order.map { MapSettings.standard($0).mass } == order.map { MapSettings.standard($0).mass }.sorted(by: >))
}
