package cc.craftingtable.builderos

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.material3.Slider
import androidx.compose.material3.SliderDefaults
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.alpha
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.semantics.stateDescription
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.util.Locale

/** The map's settings, under the map so every change can be seen. Same as MapMenu.swift on the Mac. */
@Composable
fun MapMenu(s: OrgState, stage: MapStage, modifier: Modifier) {
    val m = stage.settings
    fun set(new: MapSettings) = stage.change(new)
    LazyColumn(modifier, contentPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 4.dp, bottom = 90.dp), verticalArrangement = Arrangement.spacedBy(12.dp)) {
        item {
            Card(title = "Forces") {
                Knob("Gravity", m.pull, MapSettings.PULL) { set(m.copy(pull = it)) }
                Knob("Repel", m.repel, MapSettings.REPEL) { set(m.copy(repel = it)) }
                Knob("Link force", m.link, MapSettings.LINK) { set(m.copy(link = it)) }
                Knob("Link length", m.length, MapSettings.LENGTH) { set(m.copy(length = it)) }
                if (!m.forcesAreStandard) Action("Reset forces") { set(m.resetForces()) }
            }
        }
        item {
            Card(title = "Mass and gravity by type") {
                val lead = s.agent(s.coordinator)?.name
                listOfNotNull(lead?.let { NodeKind.CORE to it }, NodeKind.DEPARTMENT to "Departments", NodeKind.AGENT to "Agents",
                    NodeKind.GOAL to "Goals", NodeKind.PROJECT to "Projects", NodeKind.TASK to "Tasks").forEach { (kind, name) ->
                    val w = m[kind]
                    Row(Modifier.padding(top = 8.dp), verticalAlignment = Alignment.CenterVertically) {
                        Canvas(Modifier.size(22.dp)) {
                            if (kind == NodeKind.CORE) core(name, null, emptyList(), center, size.width / 2, 1f)
                            else glyph(MapNode("", kind, "", name, "", TaskStatus.DOING, 0.4f), center, size.width * (if (kind == NodeKind.TASK) 0.26f else 0.45f), 1f)
                        }
                        Text(name, Modifier.padding(start = 10.dp), fontSize = 14.sp, fontWeight = FontWeight.Medium, color = C.text)
                    }
                    Row(horizontalArrangement = Arrangement.spacedBy(16.dp)) {
                        Knob("Mass", w.mass, MapSettings.MASS, 0, Modifier.weight(1f)) { set(m.with(kind, w.copy(mass = it))) }
                        // The coordinator is pinned to the middle, so only its mass matters.
                        if (kind != NodeKind.CORE) Knob("Gravity", w.gravity, MapSettings.GRAVITY, 1, Modifier.weight(1f)) { set(m.with(kind, w.copy(gravity = it))) }
                        else Box(Modifier.weight(1f))
                    }
                }
            }
        }
        item {
            Card(title = "Show and hide") {
                s.departments.forEach { d ->
                    Shown(d.name, "department:${d.id}" in m.hidden, true, { set(m.toggle("department:${d.id}")) }) {
                        Box(Modifier.width(24.dp), contentAlignment = Alignment.Center) { Dot(C.department(d.id), 10) }
                    }
                    // An agent with two departments is listed once, under the first.
                    s.agents.filter { a -> s.departments.firstOrNull { a.id in it.agents }?.id == d.id }.forEach { a ->
                        val gone = m.hides(a.id, s)
                        val byDepartment = gone && "agent:${a.id}" !in m.hidden
                        Shown(a.name, gone, !byDepartment, { set(m.toggle("agent:${a.id}")) }, Modifier.padding(start = 24.dp)) { Avatar(a.name, C.department(d.id), 24) }
                    }
                }
                if (m.hidden.isNotEmpty()) Action("Show everything") { set(m.copy(hidden = emptySet())) }
            }
        }
    }
}

@Composable
private fun Knob(name: String, value: Double, range: ClosedFloatingPointRange<Float>, digits: Int = 1, modifier: Modifier = Modifier, set: (Double) -> Unit) {
    Column(modifier.padding(top = 6.dp)) {
        Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.SpaceBetween) {
            Text(name, fontSize = 12.sp, color = C.muted)
            Text(String.format(Locale.US, "%.${digits}f", value), fontSize = 12.sp, color = C.muted)
        }
        Slider(value.toFloat().coerceIn(range), { set(it.toDouble()) }, Modifier.height(34.dp).semantics { contentDescription = name }, valueRange = range,
            colors = SliderDefaults.colors(thumbColor = C.text, activeTrackColor = C.muted, inactiveTrackColor = C.lineStrong))
    }
}

@Composable
private fun Shown(name: String, gone: Boolean, enabled: Boolean, toggle: () -> Unit, modifier: Modifier = Modifier, icon: @Composable () -> Unit) {
    Row(modifier.fillMaxWidth().clickable(enabled = enabled, onClick = toggle).heightIn(min = 44.dp).alpha(if (gone) 0.5f else 1f)
        .semantics { stateDescription = if (gone) "Hidden" else "Shown" }, verticalAlignment = Alignment.CenterVertically) {
        icon()
        Text(name, Modifier.weight(1f).padding(start = 10.dp), fontSize = 14.sp, color = C.text)
        Text(if (gone) "Hidden" else "Shown", fontSize = 12.sp, color = C.muted)
    }
}

@Composable
private fun Action(label: String, onClick: () -> Unit) =
    Text(label, Modifier.padding(top = 8.dp).clickable(onClick = onClick).padding(vertical = 12.dp), fontSize = 13.sp, fontWeight = FontWeight.Medium, color = C.accent)
