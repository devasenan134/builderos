import Foundation
import Testing
@testable import BuilderCore

private func graph() throws -> MapGraph {
    let json = """
    {"departments":[{"id":"engineering","name":"Engineering","agents":["hermes"],"owns":[]},
                    {"id":"career","name":"Career","agents":["scout"],"owns":[]},
                    {"id":"hobbies","name":"Hobbies","agents":["hermes"],"owns":[]}],
     "agents":[{"id":"hermes","name":"Hermes","platform":"hermes","machines":"","departments":[],"owns":[],"workspace":""},
               {"id":"scout","name":"Scout","platform":"hermes","machines":"","departments":[],"owns":[],"workspace":""}],
     "projects":[{"id":"noteblock","title":"Noteblock","department":"hobbies","status":"","next":"","path":""}],
     "goals":[],
     "tasks":[{"id":"t1","title":"Doing","status":"doing","department":"hobbies","project":"noteblock","owner":"hermes"},
              {"id":"t2","title":"Later","status":"todo","department":"hobbies","project":"noteblock","owner":"hermes"}]}
    """
    return MapGraph(try JSONDecoder().decode(OrgState.self, from: Data(json.utf8)))
}

private func names(_ flows: [LiveGlow.Flow], _ g: MapGraph) -> Set<String> {
    Set(flows.map { "\(g.nodes[$0.from].id) > \(g.nodes[$0.to].id)" })
}

@Test func workLightsThePathToTheProject() throws {
    let g = try graph()
    let glow = LiveGlow(LiveReport(sessions: [.init(agent: "hermes", project: "noteblock", state: .working)]), on: g)
    #expect(names(glow.working, g) == ["agent:hermes > department:hobbies", "department:hobbies > project:noteblock", "agent:hermes > task:t1"])
    #expect(Set(glow.busy.map { g.nodes[$0].id }) == ["agent:hermes", "project:noteblock"])
}

@Test func standingByGlowsToEveryDepartmentButNotOverWork() throws {
    let g = try graph()
    let both = LiveReport(sessions: [.init(agent: "hermes", project: "noteblock", state: .working), .init(agent: "hermes", state: .ready), .init(agent: "scout", state: .ready)])
    let glow = LiveGlow(both, on: g)
    #expect(names(glow.ready, g) == ["agent:hermes > department:engineering", "agent:scout > department:career"])
    #expect(both.state(of: "hermes") == .working && both.state(of: "scout") == .ready && both.state(of: "reel") == nil)
}

@Test func codingSessionsWithoutAnAgentLightTheProject() throws {
    let g = try graph()
    let glow = LiveGlow(LiveReport(sessions: [.init(agent: nil, project: "noteblock", state: .working, app: "claude")]), on: g)
    #expect(names(glow.working, g) == ["department:hobbies > project:noteblock"])
}

@Test func unknownNamesAreIgnored() throws {
    let g = try graph()
    let glow = LiveGlow(LiveReport(sessions: [.init(agent: "ghost", project: "gone", state: .working), .init(agent: "ghost", state: .ready)]), on: g)
    #expect(glow == LiveGlow())
}

@Test func decodesLiveReport() throws {
    let json = #"{"sessions":[{"agent":null,"project":"r1","state":"working","permanent":false,"app":"claude","since":5,"machine":"mac"}],"machines":["mac"]}"#
    let r = try JSONDecoder().decode(LiveReport.self, from: Data(json.utf8))
    #expect(r.working.first?.appName == "Claude Code" && r.working.first?.machineName == "MacBook")
}

@Test func datesReadNaturally() {
    #expect(Dates.short("2027-01-04", today: "2027-01-01") == "Jan 4")
    #expect(Dates.short("2028-12-31", today: "2027-01-01") == "Dec 31, 2028")
    #expect(Dates.short("soon", today: "2027-01-01") == "soon")
    #expect(Dates.ago(days: 0) == "today" && Dates.ago(days: 9) == "9d ago")
}

@Test func coordinatorSitsInTheMiddleAndLooksAfterEveryAgent() throws {
    var s = try JSONDecoder().decode(OrgState.self, from: Data("""
    {"departments":[{"id":"engineering","name":"Engineering","agents":["hermes"],"owns":[]},{"id":"career","name":"Career","agents":["scout"],"owns":[]},{"id":"personal","name":"Personal","agents":["robin"],"owns":[]}],
     "agents":[{"id":"robin","name":"Robin","platform":"hermes","machines":"","departments":["personal"],"owns":[],"workspace":""},
               {"id":"hermes","name":"Hermes","platform":"hermes","machines":"","departments":["engineering"],"owns":[],"workspace":""},
               {"id":"scout","name":"Scout","platform":"hermes","machines":"","departments":["career"],"owns":[],"workspace":""}],
     "projects":[],"goals":[],"tasks":[],"coordinator":"hermes"}
    """.utf8))
    let g = MapGraph(s)
    let core = try #require(g.nodes.firstIndex { $0.kind == .core })
    #expect(g.nodes[core].id == "agent:hermes")
    #expect(Set(g.neighbourhood(of: core).map { g.nodes[$0].id }) == ["agent:hermes", "department:engineering", "agent:scout"])
    var l = MapLayout(g)
    l.held = core; l.move(core, to: .init(200, 90)); l.step()
    #expect(l.at[core] == .init(200, 90))
    l.held = nil; l.warm(); l.settle()
    #expect(abs(l.at[core].x) < 0.5 && abs(l.at[core].y) < 0.5)
    // Standing by glows to its departments, not to everyone it looks after.
    #expect(LiveGlow(LiveReport(sessions: [.init(agent: "hermes", state: .ready)]), on: g).ready.count == 1)
    s.coordinator = nil
    #expect(!MapGraph(s).nodes.contains { $0.kind == .core })
}

@Test func healthDecodesAndPointsAtItsTask() throws {
    let json = #"{"sessions":[],"machines":[],"health":{"at":5,"level":"attention","issues":[{"key":"due:t-20270101-ab12","level":"attention","text":"Due","agent":null},{"key":"nightly","level":"attention","text":"Off","agent":null}]}}"#
    let h = try #require(try JSONDecoder().decode(LiveReport.self, from: Data(json.utf8)).health)
    #expect(h.level == .attention && h.issues.map(Health.task) == ["t-20270101-ab12", nil])
    #expect(try JSONDecoder().decode(LiveReport.self, from: Data(#"{"sessions":[],"machines":[]}"#.utf8)).health == nil)
}

@Test func needsAndNewStatesDecode() throws {
    let json = #"{"departments":[],"agents":[],"projects":[],"goals":[],"tasks":[],"needs":[{"key":"blocked:t-1","kind":"blocked","level":"attention","title":"Stuck","detail":"Scout is blocked","task":"t-1","agent":"scout"}]}"#
    #expect(try JSONDecoder().decode(OrgState.self, from: Data(json.utf8)).needs?.first?.task == "t-1")
    #expect(try JSONDecoder().decode(OrgState.self, from: Data(#"{"departments":[],"agents":[],"projects":[],"goals":[],"tasks":[]}"#.utf8)).needs == nil)
    let live = #"{"machines":[],"sessions":[{"agent":"a","state":"waiting","permanent":true,"app":"orca","machine":"mac"},{"agent":"b","state":"brand-new","permanent":true,"app":"orca","machine":"mac"}]}"#
    let r = try JSONDecoder().decode(LiveReport.self, from: Data(live.utf8))
    #expect(r.state(of: "a") == .waiting && r.state(of: "b") == .ready && r.state(of: "c") == nil)
}
