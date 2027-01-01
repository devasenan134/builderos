package cc.craftingtable.builderos

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Build
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.SpanStyle
import androidx.compose.ui.text.buildAnnotatedString
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.withStyle
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.serialization.Serializable
import java.time.LocalDate
import java.time.OffsetDateTime
import java.time.ZoneId
import java.time.format.DateTimeFormatter
import java.time.format.FormatStyle

/** One thing somebody did, worked out by the server. Kinds: done, doing, blocked, answered, commits. */
@Serializable
data class Activity(
    val key: String, val kind: String, val at: String, val agent: String? = null, val title: String, val detail: String = "",
    val task: String? = null, val project: String? = null, val department: String? = null,
) {
    val verb get() = when (kind) {
        "done" -> "Finished"; "doing" -> "Working on it"; "blocked" -> "Blocked"; "answered" -> "Answered"; "commits" -> "Code"
        else -> kind.replaceFirstChar { it.uppercase() }
    }
}

/** The feed cut into local days. Same rules as Feed in Activity.swift. */
object Feed {
    data class Day(val date: LocalDate, val title: String, val summary: String, val items: List<Activity>)

    fun time(a: Activity, zone: ZoneId = ZoneId.systemDefault()) = runCatching { OffsetDateTime.parse(a.at).atZoneSameInstant(zone) }.getOrNull()

    /** Everyone who appears, in the order the org chart lists them, the owner last. */
    fun people(items: List<Activity>, s: OrgState) = items.mapNotNull { it.agent }.toSet().let { seen -> (s.agents.map { it.id } + s.owner.id).filter { it in seen } }

    fun days(items: List<Activity>, today: LocalDate, agent: String? = null, zone: ZoneId = ZoneId.systemDefault()): List<Day> =
        items.filter { agent == null || it.agent == agent }.mapNotNull { a -> time(a, zone)?.let { it.toLocalDate() to a } }
            .groupBy({ it.first }, { it.second }).toSortedMap(reverseOrder()).map { (d, list) ->
                val done = list.count { it.kind == "done" }
                val blocked = list.count { it.kind == "blocked" }
                val title = when (d) { today -> "Today"; today.minusDays(1) -> "Yesterday"; else -> d.format(DateTimeFormatter.ofPattern("EEEE, MMM d")) }
                Day(d, title, listOfNotNull("$done finished".takeIf { done > 0 }, "$blocked blocked".takeIf { blocked > 0 }).joinToString(" \u00b7 "), list)
            }
}

/** What every agent did, day by day, for the last week. */
@Composable
fun ActivityScreen(ui: UiState, open: (TaskItem) -> Unit) {
    val s = ui.org
    var who by rememberSaveable { mutableStateOf<String?>(null) }
    val days = Feed.days(s.activity, LocalDate.now(), who)
    LazyColumn(contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 96.dp), verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item { PageTitle("Activity", "What everyone did in the last 7 days") }
        item {
            Row(Modifier.horizontalScroll(rememberScrollState()), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
                Chip("Everyone", who == null) { who = null }
                Feed.people(s.activity, s).forEach { id -> Chip(s.ownerName(id), who == id, C.department(s.agent(id)?.departments?.firstOrNull())) { who = id } }
            }
        }
        if (days.isEmpty()) item { Card { Empty(if (ui.loaded == null) "Waiting for the server." else "Nothing in the last 7 days.") } }
        items(days, key = { it.date.toString() }) { d ->
            Card(title = d.title, subtitle = d.summary.ifEmpty { null }) { d.items.forEach { ActivityRow(s, it, false, open) } }
        }
    }
}

/** The newest entries of today, on the Today page. */
@Composable
fun ActivityCard(ui: UiState, open: (TaskItem) -> Unit, seeAll: () -> Unit) {
    val today = Feed.days(ui.org.activity, LocalDate.now()).firstOrNull { it.title == "Today" }
    Card(title = "Activity", subtitle = today?.summary?.ifEmpty { null }) {
        if (today == null) Empty("Nothing yet today.")
        today?.items?.take(5)?.forEach { ActivityRow(ui.org, it, true, open) }
        Text("See all", Modifier.fillMaxWidth().clickable(onClick = seeAll).padding(top = 14.dp, bottom = 10.dp), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = C.accent)
    }
}

@Composable
private fun ActivityRow(s: OrgState, a: Activity, brief: Boolean, open: (TaskItem) -> Unit) {
    val task = a.task?.let { id -> s.tasks.firstOrNull { it.id == id } }
    val color = when (a.kind) { "done" -> C.green; "doing" -> C.accent; "blocked" -> C.red; else -> C.muted }
    Row(Modifier.fillMaxWidth().clickable(enabled = task != null) { task?.let(open) }.padding(vertical = if (brief) 8.dp else 10.dp)) {
        if (a.agent != null) Avatar(s.ownerName(a.agent), C.department(s.agent(a.agent)?.departments?.firstOrNull()), 32)
        else C.department(a.department).let { c ->
            Box(Modifier.size(32.dp).clip(RoundedCornerShape(6.dp)).background(c.copy(alpha = 0.14f)), contentAlignment = Alignment.Center) {
                Icon(Icons.Filled.Build, null, Modifier.size(15.dp), tint = c)
            }
        }
        Column(Modifier.weight(1f).padding(start = 12.dp), verticalArrangement = Arrangement.spacedBy(2.dp)) {
            Row {
                Text(a.title, Modifier.weight(1f), fontSize = 14.sp, lineHeight = 19.sp, fontWeight = FontWeight.Medium, color = C.text, maxLines = if (brief) 1 else 2, overflow = TextOverflow.Ellipsis)
                Feed.time(a)?.let { Text(it.format(DateTimeFormatter.ofLocalizedTime(FormatStyle.SHORT)), Modifier.padding(start = 10.dp, top = 2.dp), fontSize = 12.sp, color = C.faint) }
            }
            Text(buildAnnotatedString {
                if (a.agent != null) append(s.ownerName(a.agent) + " \u00b7 ")
                withStyle(SpanStyle(color = color)) { append(a.verb) }
                if (a.kind != "commits") s.project(a.project)?.let { append(" \u00b7 " + it.title) }
            }, fontSize = 12.sp, color = C.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
            if (!brief && a.detail.isNotEmpty()) Text(a.detail, fontSize = 12.sp, lineHeight = 17.sp, color = C.muted, maxLines = 4, overflow = TextOverflow.Ellipsis)
        }
    }
}
