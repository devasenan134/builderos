package cc.craftingtable.builderos

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class LiveTest {
    private val graph = MapGraph.of(OrgState(
        departments = listOf(Department("engineering", "Engineering", listOf("hermes")), Department("hobbies", "Hobbies", listOf("hermes"))),
        agents = listOf(Agent("hermes", "Hermes")),
        projects = listOf(Project("noteblock", "Noteblock", "hobbies")),
        tasks = listOf(TaskItem("t1", "Doing", TaskStatus.DOING, department = "hobbies", project = "noteblock", owner = "hermes")),
    ))
    private fun names(f: Set<Flow>) = f.map { "${graph.nodes[it.from].id} > ${graph.nodes[it.to].id}" }.toSet()

    @Test fun workLightsThePathAndStandingByTheRest() {
        val g = LiveGlow.of(LiveReport(listOf(LiveSession("hermes", "noteblock", "working"), LiveSession("hermes"))), graph)
        assertEquals(setOf("agent:hermes > department:hobbies", "department:hobbies > project:noteblock", "agent:hermes > task:t1"), names(g.working))
        assertEquals(setOf("agent:hermes > department:engineering"), names(g.ready))
    }

    @Test fun codingSessionLightsOnlyTheProjectAndUnknownNamesNothing() {
        assertEquals(setOf("department:hobbies > project:noteblock"), names(LiveGlow.of(LiveReport(listOf(LiveSession(null, "noteblock", "working"))), graph).working))
        assertEquals(LiveGlow(), LiveGlow.of(LiveReport(listOf(LiveSession("ghost", "gone", "working"))), graph))
    }

    @Test fun statesAndDates() {
        val r = LiveReport(listOf(LiveSession("scout"), LiveSession("scout", state = "working")))
        assertEquals("working", r.state("scout"))
        assertNull(r.state("reel"))
        assertEquals("Jan 4", Dates.short("2027-01-04", "2027-01-01"))
        assertEquals("today", Dates.ago(0))
    }

    @Test fun coordinatorIsLinkedToEveryAgentButThePrivateOne() {
        val s = OrgState(
            departments = listOf(Department("engineering", "Engineering", listOf("hermes")), Department("career", "Career", listOf("scout")), Department("personal", "Personal", listOf("robin"))),
            agents = listOf(Agent("hermes", "Hermes"), Agent("scout", "Scout"), Agent("robin", "Robin")), coordinator = "hermes",
        )
        val g = MapGraph.of(s)
        val core = g.nodes.indexOfFirst { it.kind == NodeKind.CORE }
        assertEquals(setOf("agent:hermes", "department:engineering", "agent:scout"), g.neighbourhood(core).map { g.nodes[it].id }.toSet())
        val l = MapLayout(g).also { it.settle() }
        assertEquals(0.0, l.x[core], 0.5)
        assertEquals("t-20270101-ab12", Health.Issue("due:t-20270101-ab12", "attention", "x").task)
        assertNull(Health.Issue("nightly", "attention", "x").task)
    }
}
