package cc.craftingtable.builderos

import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class MapTest {
    private val state = OrgState(
        departments = listOf(Department("engineering", "Engineering", listOf("hermes")), Department("career", "Career", listOf("scout", "quill"))),
        agents = listOf(Agent("hermes", "Hermes"), Agent("scout", "Scout"), Agent("quill", "Quill")),
        projects = listOf(Project("jobs", "Job search", "career")),
        goals = listOf(Goal("g1", "Land a role", department = "career")),
        tasks = (1..3).map { TaskItem("t$it", "Task $it", department = "career", goal = "g1", project = "jobs") },
    )

    private fun settled(s: OrgState = state) = MapLayout(MapGraph.of(s)).also { it.settle() }

    @Test fun oneBlockPerThing() {
        val g = MapGraph.of(state)
        assertEquals(2 + 3 + 1 + 1 + 3, g.nodes.size)
        assertEquals(g.nodes.size, g.nodes.map { it.id }.toSet().size)
    }

    @Test fun linksAreReal() {
        val g = MapGraph.of(state)
        val near = g.neighbourhood(g.nodes.indexOfFirst { it.id == "task:t1" }).map { g.nodes[it].id }.toSet()
        assertEquals(setOf("task:t1", "goal:g1", "project:jobs"), near)
    }

    @Test fun settlesTheSameWayWithoutOverlaps() {
        val a = settled()
        val b = settled()
        assertTrue(a.settled && a.x.contentEquals(b.x) && a.y.contentEquals(b.y))
        for (i in a.x.indices) for (j in i + 1 until a.x.size) {
            val gap = Math.hypot(a.x[i] - a.x[j], a.y[i] - a.y[j])
            assertTrue(gap > a.graph.nodes[i].kind.radius + a.graph.nodes[j].kind.radius - 1)
        }
    }

    @Test fun refreshKeepsPlaces() {
        val a = settled()
        val b = MapLayout(MapGraph.of(state.copy(tasks = state.tasks + TaskItem("t4", "New", department = "career"))), a)
        assertEquals(a.x[0], b.x[0], 0.0)
        assertFalse(b.settled)
    }

    @Test fun hitAndEmpty() {
        val a = settled()
        assertEquals(0, a.hit(a.x[0], a.y[0], 4.0))
        assertNull(a.hit(5000.0, 5000.0, 4.0))
        assertTrue(settled(OrgState()).x.isEmpty())
    }

    @Test fun namesTakeFreeRoomInOrder() {
        val size = Size(60f, 14f)
        val p = Offset(100f, 100f)
        val placer = LabelPlacer(listOf(Rect(p, 10f)))
        val below = placer.place(size, p, 10f, 4f)!!
        val above = placer.place(size, p, 10f, 4f)!!
        assertTrue(below.top > 110 && above.bottom < 90)
        repeat(2) { placer.place(size, p, 10f, 4f) }
        assertNull(placer.place(size, p, 10f, 4f))
        assertEquals(below, placer.place(size, p, 10f, 4f, always = true))
    }

    @Test fun hidingTakesContentsAndAgents() {
        val ids = MapGraph.of(state, MapSettings(hidden = setOf("department:career"))).nodes.map { it.id }
        assertEquals(listOf("department:engineering", "agent:hermes"), ids)
        val one = MapGraph.of(state, MapSettings(hidden = setOf("agent:scout"))).nodes.map { it.id }.toSet()
        assertEquals(setOf("agent:scout"), MapGraph.of(state).nodes.map { it.id }.toSet() - one)
    }

    /** Average distance from the middle over several graphs: blocks start where their names put them, so one graph is partly luck. */
    private fun spread(s: MapSettings): Double = (0 until 8).map { n ->
        val named = state.copy(
            departments = state.departments.map { d -> d.copy(agents = d.agents.map { it + n }) },
            agents = state.agents.map { it.copy(id = it.id + n) },
        )
        MapLayout(MapGraph.of(named)).also { it.settings = s; it.settle() }.let { l -> l.x.indices.sumOf { Math.hypot(l.x[it], l.y[it]) } / l.x.size }
    }.average()

    @Test fun forcesDoWhatTheyAreNamedAfter() {
        val normal = spread(MapSettings())
        assertTrue(spread(MapSettings(pull = 3.0)) < normal)
        assertTrue(spread(MapSettings(repel = 3.0)) > normal)
        assertTrue(spread(MapSettings(length = 2.5)) > normal)
        assertTrue(spread(MapSettings().with(NodeKind.TASK, MapSettings.Weight(20.0, 0.6))) > normal)
    }

    @Test fun settingsSurviveSavingAndReset() {
        val m = MapSettings(repel = 2.0, hidden = setOf("agent:robin")).with(NodeKind.GOAL, MapSettings.Weight(12.0, 1.0))
        assertEquals(m, Json.decodeFromString<MapSettings>(Json.encodeToString(m)))
        assertTrue(m.resetForces().forcesAreStandard && m.resetForces().hidden == setOf("agent:robin"))
        assertEquals(MapSettings(), MapSettings().with(NodeKind.TASK, MapSettings.standard(NodeKind.TASK)))
    }

    @Test fun versionsAndChecksums() {
        assertTrue(Updates.isNewer("0.10.0", "0.9.1"))
        assertFalse(Updates.isNewer("0.2.0", "0.2.0"))
        val abc = "sha256:ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"
        assertTrue(Updates.matches("abc".toByteArray(), abc))
        assertFalse(Updates.matches("abd".toByteArray(), abc))
        assertFalse(Updates.matches("abc".toByteArray(), null))
    }
}
