import Foundation
import Testing
@testable import BuilderCore

private let json = """
{"owner":{"id":"alex","name":"Alex"},"departments":[{"id":"career","name":"Career","agents":["scout"],"owns":["Job search"]}],
 "agents":[{"id":"scout","name":"Scout","platform":"hermes","machines":"Omen","departments":["career"],"owns":["Job search"],"workspace":"Documents/Hermes/Scout"}],
 "projects":[{"id":"r1","title":"R1","department":"engineering","status":"","next":"—","path":"~/x","last_commit":"2026-12-02","days":30},
             {"id":"noteblock","title":"Noteblock","department":"hobbies","status":"","next":"song import","path":"~/y","last_commit":"2027-01-01","days":0},
             {"id":"wardrobe","title":"Wardrobe","department":"engineering","status":"","next":"","path":"~/z","last_commit":null,"days":null}],
 "goals":[{"id":"g-20270101-aaaa","title":"Land a role","status":"active","department":"career","target":"2027-03-31"}],
 "tasks":[
  {"id":"t-20270101-0001","title":"Mine, later","status":"todo","owner":"alex","due":"2027-02-01","goal":"g-20270101-aaaa"},
  {"id":"t-20270101-0002","title":"Blocked agent","status":"blocked","owner":"scout"},
  {"id":"t-20270101-0003","title":"Mine, overdue","status":"todo","owner":"alex","due":"2026-12-20"},
  {"id":"t-20270101-0004","title":"Agent doing","status":"doing","owner":"scout","goal":"g-20270101-aaaa"},
  {"id":"t-20270101-0005","title":"Done","status":"done","owner":"alex","goal":"g-20270101-aaaa","done":"2026-12-31T10:00:00-05:00","updated":"2026-12-31T10:00:00-05:00"},
  {"id":"t-20270101-0006","title":"Mine, doing","status":"doing","owner":"alex"}
 ]}
"""

private func state() throws -> OrgState { try JSONDecoder().decode(OrgState.self, from: Data(json.utf8)) }

@Test func decodesServerState() throws {
    let s = try state()
    #expect(s.projects.count == 3)
    #expect(s.projects[2].days == nil)
    #expect(s.ownerName("scout") == "Scout")
    #expect(s.ownerName("alex") == "Alex")
    #expect(s.ownerName(nil) == "Unassigned")
}

@Test func overdueIgnoresDoneAndFutureDates() throws {
    let s = try state()
    #expect(Insights.isOverdue(s.tasks[2], today: "2027-01-01"))
    #expect(!Insights.isOverdue(s.tasks[0], today: "2027-01-01"))
}

@Test func projectBuckets() throws {
    let s = try state()
    #expect(Insights.moving(s).map(\.id) == ["noteblock"])
    #expect(Insights.stalled(s).map(\.id) == ["r1"])
    #expect(!s.projects[0].hasNextStep && s.projects[1].hasNextStep)
}

@Test func goalProgressCountsLinkedTasks() throws {
    let s = try state()
    #expect(Insights.progress(of: s.goals[0], in: s) == .init(done: 1, total: 3))
}

@Test func doneThisWeek() throws {
    let s = try state()
    let cutoff = Insights.parseISO("2026-12-25T00:00:00-05:00")!
    #expect(Insights.doneSince(s, cutoff: cutoff) == 1)
    #expect(Insights.doneSince(s, cutoff: Insights.parseISO("2027-01-01T00:00:00-05:00")!) == 0)
}

@Test func boardColumns() throws {
    let s = try state()
    #expect(Insights.column(.todo, s.tasks).map(\.title) == ["Mine, overdue", "Mine, later"])
    #expect(Insights.column(.done, s.tasks).count == 1)
}

@Test func draftRoundTripsThroughJSON() throws {
    let d = TaskDraft(TaskItem(id: "t-20270101-0009", title: "x", status: .blocked, department: "career"))
    let back = try JSONDecoder().decode(TaskDraft.self, from: try JSONEncoder().encode(d))
    #expect(back == d)
    #expect(String(decoding: try JSONEncoder().encode(d), as: UTF8.self).contains("\"status\":\"blocked\""))
}

@Test func relativeTime() {
    let now = Insights.parseISO("2027-01-01T12:00:00Z")!
    #expect(Insights.relative("2027-01-01T11:59:30Z", now: now) == "just now")
    #expect(Insights.relative("2027-01-01T10:00:00Z", now: now) == "2h ago")
    #expect(Insights.relative(nil, now: now) == "")
}
