package cc.craftingtable.builderos

import kotlinx.serialization.json.Json
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import java.time.OffsetDateTime

/** Mirrors macos/Tests/BuilderCoreTests so both apps agree on the same rules. */
class InsightsTest {
    private val json = Json { ignoreUnknownKeys = true }
    private val state = json.decodeFromString<OrgState>(
        """
        {"owner":{"id":"alex","name":"Alex"},"departments":[{"id":"career","name":"Career","agents":["scout"],"owns":["Job search"]}],
         "agents":[{"id":"scout","name":"Scout","platform":"hermes","machines":"Omen","departments":["career"],"owns":[],"workspace":""}],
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
    )

    @Test fun decodes() {
        assertEquals(3, state.projects.size)
        assertEquals("Scout", state.ownerName("scout"))
        assertEquals("Unassigned", state.ownerName(null))
    }

    @Test fun onlyNewNeedsAreAnnounced() {
        fun need(key: String) = Need(key, "blocked", "attention", key)
        assertEquals(listOf("b"), NeedsWorker.fresh(listOf(need("a"), need("b")), setOf("a", "gone")).map { it.key })
    }

    @Test fun overdue() {
        assertTrue(Insights.isOverdue(state.tasks[2], "2027-01-01"))
        assertFalse(Insights.isOverdue(state.tasks[0], "2027-01-01"))
    }

    @Test fun buckets() {
        assertEquals(listOf("noteblock"), Insights.moving(state).map { it.id })
        assertEquals(listOf("r1"), Insights.stalled(state).map { it.id })
    }

    @Test fun progress() = assertEquals(1 to 3, Insights.progress(state.goals[0], state))

    @Test fun doneSince() {
        assertEquals(1, Insights.doneSince(state, OffsetDateTime.parse("2026-12-25T00:00:00-05:00")))
        assertEquals(0, Insights.doneSince(state, OffsetDateTime.parse("2027-01-01T00:00:00-05:00")))
    }

    @Test fun draftJson() {
        val enc = Json { encodeDefaults = true }
        val s = enc.encodeToString(TaskDraft.serializer(), TaskDraft(title = "x", status = TaskStatus.BLOCKED))
        assertTrue(s, s.contains("\"status\":\"blocked\""))
    }

    @Test fun relative() {
        val now = OffsetDateTime.parse("2027-01-01T12:00:00Z")
        assertEquals("just now", Insights.relative("2027-01-01T11:59:30Z", now))
        assertEquals("2h ago", Insights.relative("2027-01-01T10:00:00Z", now))
    }
}
