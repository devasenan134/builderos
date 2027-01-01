package cc.craftingtable.builderos

import android.provider.Settings
import androidx.activity.compose.BackHandler
import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.clickable
import androidx.compose.foundation.gestures.awaitEachGesture
import androidx.compose.foundation.gestures.awaitFirstDown
import androidx.compose.foundation.gestures.calculateCentroid
import androidx.compose.foundation.gestures.calculatePan
import androidx.compose.foundation.gestures.calculateZoom
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableIntStateOf
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.produceState
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberUpdatedState
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.runtime.withFrameMillis
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.draw.clipToBounds
import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.geometry.isSpecified
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.input.pointer.pointerInput
import androidx.compose.ui.input.pointer.positionChange
import androidx.compose.ui.layout.onSizeChanged
import androidx.compose.ui.platform.LocalContext
import androidx.compose.ui.semantics.contentDescription
import androidx.compose.ui.semantics.semantics
import androidx.compose.ui.text.TextMeasurer
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.drawText
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.text.rememberTextMeasurer
import androidx.compose.ui.unit.IntSize
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Where the map is and how it's being looked at. Kept in the view model, so it survives tab switches. */
class MapStage {
    var layout by mutableStateOf(MapLayout(MapGraph()))
        private set
    /** Bumped on every change; reading it while drawing is what redraws the map. */
    var tick by mutableIntStateOf(0)
        private set
    var moving by mutableStateOf(false)
        private set
    var fitting by mutableStateOf(true)
        private set
    var zoom = 1f
        private set
    private var pan = Offset.Zero
    private var size = IntSize.Zero
    private var density = 1f
    /** The department (or the coordinator and its agents) to fill the view with; null shows the whole map. */
    private var framed: String? = null
    /** The settings are open under the map. */
    var menu by mutableStateOf(false)
    var settings by mutableStateOf(MapSettings())
        private set
    private var state = OrgState()
    /** Saves the settings; set by the view model. */
    var onChange: (MapSettings) -> Unit = {}

    /** Changes take effect at once. */
    fun change(s: MapSettings, save: Boolean = true) {
        if (s == settings) return
        val hid = s.hidden != settings.hidden
        settings = s
        layout.settings = s
        if (hid) load(state)
        layout.warm(0.5)
        moving = true
        if (save) onChange(s)
    }

    fun load(s: OrgState) {
        state = s
        val g = MapGraph.of(s, settings)
        if (g == layout.graph) return
        layout = MapLayout(g, layout.takeIf { it.graph.nodes.isNotEmpty() }).also { it.aspect = aspect(); it.settings = settings }
        moving = true
        tick++
    }

    fun resize(s: IntSize, d: Float) {
        size = s; density = d
        val before = layout.aspect
        layout.aspect = aspect()
        if (abs(before - layout.aspect) > 0.05) { layout.warm(); moving = true }   // settle into the new shape
        if (fitting) fit()
    }

    private fun aspect() = if (size.height == 0) 1.0 else size.width.toDouble() / size.height

    fun step() {
        layout.step()
        if (fitting) fit() else tick++
        if (layout.settled) moving = false
    }

    fun settle() { layout.settle(); moving = false; if (fitting) fit() else tick++ }

    fun fit() {
        fitting = true
        tick++
        if (size.width == 0 || layout.x.isEmpty()) return
        val g = layout.graph
        val lead = g.nodes.indexOfFirst { it.kind == NodeKind.CORE }
        val shown = (if (framed == CORE && lead >= 0) g.neighbourhood(lead).filter { g.nodes[it].kind != NodeKind.TASK }
            else g.nodes.indices.filter { framed == null || g.nodes[it].department == framed })
            .ifEmpty { layout.graph.nodes.indices.toList() }
        val left = shown.minOf { layout.x[it] }
        val right = shown.maxOf { layout.x[it] }
        val top = shown.minOf { layout.y[it] }
        val bottom = shown.maxOf { layout.y[it] }
        val w = (right - left).coerceAtLeast(1.0)
        val h = (bottom - top).coerceAtLeast(1.0)
        zoom = min(2.0, min((size.width / density - 84) / w, (size.height / density - 84) / h)).toFloat()
        val k = zoom * density
        pan = Offset(-((left + right) / 2 * k).toFloat(), -((top + bottom) / 2 * k).toFloat() - 8 * density)
    }

    fun frame(department: String?) {
        if (framed == department) return
        framed = department
        fit()
    }

    fun screen(i: Int) = Offset(size.width / 2f + pan.x + (layout.x[i] * zoom * density).toFloat(), size.height / 2f + pan.y + (layout.y[i] * zoom * density).toFloat())
    private fun worldX(p: Offset) = ((p.x - size.width / 2f - pan.x) / zoom / density).toDouble()
    private fun worldY(p: Offset) = ((p.y - size.height / 2f - pan.y) / zoom / density).toDouble()

    fun hit(p: Offset) = layout.hit(worldX(p), worldY(p), 14.0 / zoom)

    fun panBy(d: Offset) { fitting = false; pan += d; tick++ }

    /** Zoom so that the point between the fingers stays put. */
    fun zoomBy(f: Float, at: Offset) {
        val x = worldX(at)
        val y = worldY(at)
        fitting = false
        zoom = (zoom * f).coerceIn(0.25f, 6f)
        pan = Offset(at.x - size.width / 2f - (x * zoom * density).toFloat(), at.y - size.height / 2f - (y * zoom * density).toFloat())
        tick++
    }

    fun drag(i: Int, to: Offset) {
        fitting = false
        layout.held = i
        layout.warm()
        layout.move(i, worldX(to), worldY(to))
        moving = true
        tick++
    }

    fun release() { layout.held = null }
}

@Composable
fun MapScreen(ui: UiState, stage: MapStage, open: (TaskItem) -> Unit) {
    val s = ui.org
    var focus by rememberSaveable { mutableStateOf<String?>(null) }
    BackHandler(enabled = stage.menu) { stage.menu = false }
    val context = LocalContext.current
    val animate = remember { Settings.Global.getFloat(context.contentResolver, Settings.Global.ANIMATOR_DURATION_SCALE, 1f) > 0f }
    LaunchedEffect(s) { stage.load(s) }
    LaunchedEffect(focus) { stage.frame(focus) }
    // Runs only while something moves; a settled map costs nothing.
    LaunchedEffect(stage.moving) {
        if (!animate && stage.layout.held == null) stage.settle()
        while (stage.moving) { withFrameNanos { }; stage.step() }
    }
    val tap by rememberUpdatedState { i: Int? ->
        val n = i?.let { stage.layout.graph.nodes[it] }
        when {
            n == null -> focus = null
            n.kind == NodeKind.CORE -> focus = if (focus == CORE) null else CORE
            n.kind == NodeKind.TASK && focus == n.department -> s.tasks.firstOrNull { it.id == n.ref }?.let(open)
            n.kind == NodeKind.DEPARTMENT && focus == n.department -> focus = null
            else -> focus = n.department.ifEmpty { null }
        }
        if (focus != null) stage.menu = false
    }
    val names = rememberTextMeasurer(cacheSize = 96)
    val glow = remember(ui.live, s, stage.layout.graph) { LiveGlow.of(ui.live, stage.layout.graph) }
    // Frames are only asked for while someone is working.
    val flowing = animate && glow.working.isNotEmpty()
    val clock = produceState(0.0, flowing) {
        if (!flowing) return@produceState
        val start = withFrameMillis { it }
        var last = 0L
        while (true) withFrameMillis { now -> if (now - last >= 30) { last = now; value = (now - start) / 1000.0 } }
    }
    Column(Modifier.fillMaxSize()) {
        if (focus == null && !stage.menu) LiveLine(ui, stage.settings, Modifier.fillMaxWidth().padding(horizontal = 16.dp))
        Box(Modifier.fillMaxWidth().weight(if (stage.menu) 0.5f else if (focus == null) 1f else 0.56f).clipToBounds()) {
            Canvas(
                Modifier.fillMaxSize()
                    .semantics { contentDescription = "Map: " + s.departments.joinToString { it.name } }
                    .pointerInput(stage) {
                        awaitEachGesture {
                            val down = awaitFirstDown(requireUnconsumed = false)
                            var block = stage.hit(down.position)
                            var moved = false
                            do {
                                val e = awaitPointerEvent()
                                val fingers = e.changes.filter { it.pressed }
                                if (fingers.size > 1) {
                                    moved = true; block = null
                                    stage.release()
                                    val c = e.calculateCentroid()
                                    if (c.isSpecified) { stage.panBy(e.calculatePan()); stage.zoomBy(e.calculateZoom(), c) }
                                } else fingers.firstOrNull()?.let { f ->
                                    if ((f.position - down.position).getDistance() > viewConfiguration.touchSlop) moved = true
                                    if (moved) block?.let { stage.drag(it, f.position) } ?: stage.panBy(f.positionChange())
                                }
                                e.changes.forEach { it.consume() }
                            } while (fingers.isNotEmpty())
                            stage.release()
                            if (!moved) tap(stage.hit(down.position))
                        }
                    }
                    .onSizeChanged { stage.resize(it, context.resources.displayMetrics.density) }
            ) {
                stage.tick
                map(stage, focus, names, glow, ui, if (flowing) clock.value else null)
            }
            Text(if (stage.menu) "Done" else "Adjust", fontSize = 12.sp, color = C.text, modifier = Modifier.align(Alignment.TopStart).padding(12.dp)
                .glass(RoundedCornerShape(12.dp), C.raised)
                .clickable { stage.menu = !stage.menu; focus = null }.padding(horizontal = 14.dp, vertical = 12.dp))
            if (!stage.fitting) {
                Text("Show all", fontSize = 12.sp, color = C.text, modifier = Modifier.align(Alignment.TopEnd).padding(12.dp)
                    .glass(RoundedCornerShape(12.dp), C.raised)
                    .clickable { stage.fit() }.padding(horizontal = 14.dp, vertical = 12.dp))
            }
        }
        if (stage.menu) MapMenu(s, stage, Modifier.weight(0.5f))
        if (focus == CORE) CoreDetail(ui, Modifier.weight(0.44f), open)
        focus?.let { id -> s.department(id)?.let { DepartmentDetail(ui, it, Modifier.weight(0.44f), open) } }
    }
}

private fun DrawScope.map(stage: MapStage, focus: String?, names: TextMeasurer, glow: LiveGlow, ui: UiState, time: Double?) {
    val g = stage.layout.graph
    val at = g.nodes.indices.map { stage.screen(it) }
    val grow = sqrt(stage.zoom) * density
    val near = if (focus == CORE) g.nodes.indexOfFirst { it.kind == NodeKind.CORE }.takeIf { it >= 0 }?.let { g.neighbourhood(it) } else null
    fun on(i: Int) = focus == null || near?.contains(i) ?: (g.nodes[i].department == focus || g.nodes[i].kind == NodeKind.CORE)
    for (l in g.links) {
        val a = g.nodes[l.a]
        val b = g.nodes[l.b]
        val bright = focus != null && on(l.a) && on(l.b)
        val color = C.department(if (b.kind == NodeKind.DEPARTMENT) b.department else a.department)
        val fade = if (focus == null || bright) 1f else 0.2f
        when {
            bright -> drawLine(color, at[l.a], at[l.b], (if (a.kind == NodeKind.TASK) 1.3f else 2f) * density)
            a.kind == NodeKind.CORE && b.kind == NodeKind.AGENT -> drawLine(C.muted.copy(alpha = 0.34f * fade), at[l.a], at[l.b], 1.1f * density)   // who it looks after
            a.kind != NodeKind.TASK -> drawLine(color.copy(alpha = 0.42f * fade), at[l.a], at[l.b], 1.6f * density)   // what belongs to a department
            b.kind == NodeKind.AGENT || b.kind == NodeKind.CORE -> drawLine(C.link.copy(alpha = 0.8f * fade), at[l.a], at[l.b], 0.8f * density,
                pathEffect = PathEffect.dashPathEffect(floatArrayOf(2 * density, 4 * density)))
            else -> drawLine(C.link.copy(alpha = 0.85f * fade), at[l.a], at[l.b], 0.8f * density)
        }
    }
    val lineW = { w: Float -> w * density }
    fun strength(f: Flow) = if (on(f.from) && on(f.to)) 1f else 0.2f
    for (f in glow.ready) {
        if (f.to !in at.indices || f.from !in at.indices) continue
        val c = C.department(g.nodes[f.to].department)
        drawLine(c.copy(alpha = 0.13f * strength(f)), at[f.from], at[f.to], lineW(6f), StrokeCap.Round)
        drawLine(c.copy(alpha = 0.6f * strength(f)), at[f.from], at[f.to], lineW(1.2f))
    }
    glow.working.forEachIndexed { k, f ->
        if (f.to !in at.indices || f.from !in at.indices) return@forEachIndexed
        val c = C.department(g.nodes[f.to].department)
        val s = strength(f)
        for ((w, a) in listOf(15f to 0.10f, 8f to 0.18f, 4f to 0.35f)) drawLine(c.copy(alpha = a * s), at[f.from], at[f.to], lineW(w), StrokeCap.Round)
        drawLine(c.copy(alpha = s), at[f.from], at[f.to], lineW(1.8f))
        if (time != null) for (spark in 0..1) {
            val t = ((time / 1.9 + spark / 2.0 + k * 0.31) % 1.0).toFloat()
            val p = at[f.from] + (at[f.to] - at[f.from]) * t
            val a = sin(t * PI).toFloat() * s
            halo(p, 9 * density, c, 0.9f * a)
            drawRect(Color.White.copy(alpha = a), p - Offset(1.7f * density, 1.7f * density), Size(3.4f * density, 3.4f * density))
        }
    }
    for (i in glow.busy) if (i in at.indices) halo(at[i], g.nodes[i].kind.radius.toFloat() * grow * 1.9f, C.department(g.nodes[i].department), if (on(i)) 0.6f else 0.12f)
    g.nodes.forEachIndexed { i, n ->
        val alpha = if (on(i)) 1f else 0.16f
        if (n.kind == NodeKind.CORE) core(n.label, ui.live.health?.level, ui.org.watched().filter { !stage.settings.hides(it.id, ui.org) }.map { ui.live.state(it.id) }, at[i], n.kind.radius.toFloat() * grow, alpha)
        else glyph(n, at[i], n.kind.radius.toFloat() * grow, alpha)
    }

    // Most important first, so a task never takes the room a department needs.
    val placer = LabelPlacer(g.nodes.mapIndexed { i, n -> Rect(at[i], n.kind.radius.toFloat() * grow) })
    for (i in g.nodes.indices.sortedBy { g.nodes[it].kind.ordinal }) {
        val n = g.nodes[i]
        val major = n.kind.ordinal <= NodeKind.AGENT.ordinal
        val from = when (n.kind) { NodeKind.GOAL -> 0.8f; NodeKind.PROJECT -> 0.9f; NodeKind.TASK -> 1.9f; else -> 0f }
        if (stage.zoom < from || (!on(i) && n.kind != NodeKind.DEPARTMENT)) continue
        if (at[i].x < -size.width || at[i].x > size.width * 2 || at[i].y < -size.height || at[i].y > size.height * 2) continue
        val style = when (n.kind) {
            NodeKind.CORE, NodeKind.DEPARTMENT -> TextStyle(fontSize = 13.sp, fontWeight = FontWeight.SemiBold)
            NodeKind.AGENT -> TextStyle(fontSize = 11.sp, fontWeight = FontWeight.Medium)
            NodeKind.GOAL -> TextStyle(fontSize = 11.sp, fontWeight = FontWeight.Medium)
            else -> TextStyle(fontSize = 11.sp)
        }
        // A crowded goal or project gets a second try with a shorter name.
        for (limit in if (major) listOf(34) else listOf(if (stage.zoom > 1.4f) 34 else 24, 16)) {
            val s = if (n.label.length <= limit) n.label else n.label.take(limit - 1).trim() + "…"
            val text = names.measure(s, style, maxLines = 1, softWrap = false)
            val spot = placer.place(Size(text.size.width.toFloat(), text.size.height.toFloat()), at[i], n.kind.radius.toFloat() * grow, 3 * density, major) ?: continue
            val alpha = if (on(i)) 1f else 0.3f
            drawRoundRect(C.bg.copy(alpha = 0.72f * alpha), spot.topLeft - Offset(3 * density, 0f), Size(spot.width + 6 * density, spot.height), CornerRadius(4 * density))
            drawText(text, if (major) C.text else C.muted, spot.topLeft, alpha)
            break
        }
    }
}

private fun DrawScope.halo(c: Offset, r: Float, color: Color, alpha: Float) {
    if (r <= 0f || alpha <= 0.01f) return
    drawCircle(Brush.radialGradient(listOf(color.copy(alpha = alpha), color.copy(alpha = alpha * 0.35f), color.copy(alpha = 0f)), c, r), r, c)
}

/** Who is working, in words: the glow alone shouldn't carry the meaning. */
@Composable
private fun LiveLine(ui: UiState, settings: MapSettings, modifier: Modifier) {
    val seen = ui.live.sessions.filter { s -> s.agent?.let { !settings.hides(it, ui.org) } ?: true }
    val working = seen.filter { it.working }
    val ready = (seen.mapNotNull { it.agent }.toSet() - working.mapNotNull { it.agent }.toSet()).size
    if (seen.isEmpty()) return
    Column(modifier) {
        working.take(2).forEach { s ->
            val place = ui.org.projects.firstOrNull { it.id == s.project }?.title ?: s.machineName
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(vertical = 2.dp)) {
                val dept = ui.org.projects.firstOrNull { it.id == s.project }?.department ?: ui.org.departments.firstOrNull { s.agent in it.agents }?.id
                Dot(C.department(dept), 7)
                Text("  ${s.agent?.let { ui.org.ownerName(it) } ?: s.appName} is working on $place", fontSize = 13.sp, lineHeight = 18.sp, color = C.text, maxLines = 1, overflow = TextOverflow.Ellipsis)
            }
        }
        val rest = listOfNotNull((working.size - 2).takeIf { it > 0 }?.let { "$it more working" }, ready.takeIf { it > 0 }?.let { "$it standing by" })
        if (rest.isNotEmpty()) Text(rest.joinToString(" · "), fontSize = 12.sp, lineHeight = 18.sp, color = C.muted)
    }
}

/** Focus on the coordinator instead of a department. */
private const val CORE = "@core"

/** The coordinator's report: what needs the owner, then how every agent is doing. */
@Composable
private fun CoreDetail(ui: UiState, modifier: Modifier, open: (TaskItem) -> Unit) {
    val health = ui.live.health
    val issues = health?.issues.orEmpty().sortedBy { it.level != "problem" }
    val verdict = when (health?.level) {
        "ok" -> "All is well"
        "attention" -> if (issues.size == 1) "One thing needs you" else "${issues.size} things need you"
        "problem" -> "Something is broken"
        else -> "No recent check"
    }
    val minutes = health?.let { ((System.currentTimeMillis() / 1000 - it.at) / 60).coerceAtLeast(0) }
    LazyColumn(modifier, contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 90.dp)) {
        item {
            Card(title = verdict, subtitle = when (minutes) { null -> "The last round is missing or too old"; 0L -> "Checked just now"; else -> "Checked $minutes min ago" }) {
                issues.forEach { i ->
                    val task = i.task?.let { id -> ui.org.tasks.firstOrNull { it.id == id } }
                    Row(Modifier.fillMaxWidth().clickable(enabled = task != null) { task?.let(open) }.padding(vertical = 9.dp), verticalAlignment = Alignment.CenterVertically) {
                        Dot(healthColor(i.level), 7)
                        Text(i.text, Modifier.padding(start = 10.dp), fontSize = 14.sp, lineHeight = 19.sp, color = C.text)
                    }
                }
                ui.org.watched().forEach { a ->
                    Row(Modifier.fillMaxWidth().padding(vertical = 7.dp), verticalAlignment = Alignment.CenterVertically) {
                        Avatar(a.name, C.department(ui.org.departments.firstOrNull { a.id in it.agents }?.id), 30)
                        Text(a.name, Modifier.weight(1f).padding(start = 10.dp), fontSize = 14.sp, color = C.text)
                        val state = ui.live.state(a.id)
                        if (state == null) Pill("Not seen", C.amber) else LiveBadge(state)
                    }
                }
            }
        }
    }
}

@Composable
private fun DepartmentDetail(ui: UiState, d: Department, modifier: Modifier, open: (TaskItem) -> Unit) {
    val s = ui.org
    val tasks = TaskStatus.entries.filter { it != TaskStatus.DONE }
        .flatMap { Insights.column(it, s.tasks.filter { t -> t.department == d.id }) }
    LazyColumn(modifier, contentPadding = PaddingValues(start = 16.dp, end = 16.dp, bottom = 90.dp)) {
        item {
            Card(title = d.name, subtitle = d.agents.mapNotNull { s.agent(it)?.name }.joinToString(", ")) {
                s.goals.filter { it.department == d.id && it.status == GoalStatus.ACTIVE }.forEach { GoalRow(s, it) }
                tasks.forEach { t -> TaskRow(ui, t) { open(t) } }
                if (tasks.isEmpty()) Empty("No open tasks.")
                s.projects.filter { it.department == d.id }.forEach { ProjectRow(it) }
            }
        }
    }
}

fun DrawScope.face(name: String, at: Offset, side: Float, color: Color) {
    val cell = side / 8
    PixelFace.rows(name).forEachIndexed { y, row ->
        row.forEachIndexed { x, ch ->
            if (ch != '.') drawRect(if (ch == 'o') C.bg else color, Offset(at.x + x * cell, at.y + y * cell), Size(cell + 0.5f, cell + 0.5f))
        }
    }
}
