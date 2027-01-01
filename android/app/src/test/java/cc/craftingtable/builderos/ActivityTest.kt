package cc.craftingtable.builderos

import org.junit.Assert.assertEquals
import org.junit.Test
import java.time.LocalDate
import java.time.ZoneId

class ActivityTest {
    private val items = listOf(
        Activity("a", "done", "2027-01-02T14:00:00+00:00", "scout", "a"),
        Activity("b", "blocked", "2027-01-02T03:30:00+00:00", "reel", "b"),   // 10:30 PM the day before in Toronto
        Activity("c", "commits", "2026-12-30T12:00:00-05:00", null, "c"),
        Activity("d", "done", "not a date", "scout", "d"),
    )

    @Test fun feedIsCutIntoLocalDays() {
        val zone = ZoneId.of("America/Toronto")
        val d = Feed.days(items, LocalDate.of(2027, 1, 2), zone = zone)
        assertEquals(listOf("Today" to "1 finished", "Yesterday" to "1 blocked"), d.take(2).map { it.title to it.summary })
        assertEquals(listOf("a", "b", "c"), d.flatMap { it.items }.map { it.key })
        assertEquals(listOf("b"), Feed.days(items, LocalDate.of(2027, 1, 2), "reel", zone).flatMap { it.items }.map { it.key })
    }
}
