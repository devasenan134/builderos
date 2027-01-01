import Foundation
import Testing
@testable import BuilderCore

private func item(_ key: String, _ kind: String, _ at: String, _ agent: String?) -> Activity {
    Activity(key: key, kind: kind, at: at, agent: agent, title: key, detail: "", task: nil, project: nil, department: nil)
}

private var toronto: Calendar { var c = Calendar(identifier: .gregorian); c.timeZone = TimeZone(identifier: "America/Toronto")!; return c }

@Test func feedIsCutIntoLocalDays() {
    let items = [item("a", "done", "2027-01-02T14:00:00+00:00", "scout"),
                 item("b", "blocked", "2027-01-02T03:30:00+00:00", "reel"),   // 10:30 PM the day before in Toronto
                 item("c", "commits", "2026-12-30T12:00:00-05:00", nil)]
    let now = Insights.parseISO("2027-01-02T20:00:00-05:00")!
    let d = Feed.days(items, now: now, calendar: toronto)
    #expect(d.map(\.items.count) == [1, 1, 1])
    #expect(d[0].title == "Today" && d[0].summary == "1 finished")
    #expect(d[1].title == "Yesterday" && d[1].summary == "1 blocked")
    #expect(d[2].title.contains("30") && d[2].summary.isEmpty)
    #expect(Feed.days(items, agent: "reel", now: now, calendar: toronto).flatMap(\.items).map(\.key) == ["b"])
}

@Test func stateFromAnOlderServerHasNoFeed() throws {
    let s = try JSONDecoder().decode(OrgState.self, from: Data(#"{"departments":[],"agents":[],"projects":[],"goals":[],"tasks":[]}"#.utf8))
    #expect(s.activity == nil)
}
