package cc.craftingtable.builderos

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.cos
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sin
import kotlin.math.sqrt

/** Everything in the org as blocks joined by their real links. Same rules as the Mac app's MapGraph.swift. */
enum class NodeKind(val radius: Double) { CORE(48.0), DEPARTMENT(27.0), AGENT(16.0), GOAL(11.0), PROJECT(9.0), TASK(4.5) }

data class MapNode(val id: String, val kind: NodeKind, val ref: String, val label: String, val department: String, val status: TaskStatus? = null,
    /** Goals only: how much of it is finished, 0 to 1. */
    val progress: Float = 0f)
/** The agents the coordinator looks after. The Personal department is private, so it is left out. */
fun OrgState.watched() = agents.filter { a -> a.id != coordinator && departments.none { it.id == "personal" && a.id in it.agents } }

data class MapLink(val a: Int, val b: Int)

data class MapGraph(val nodes: List<MapNode> = emptyList(), val links: List<MapLink> = emptyList()) {
    fun neighbourhood(i: Int): Set<Int> = links.fold(mutableSetOf(i)) { set, l ->
        if (l.a == i) set += l.b
        if (l.b == i) set += l.a
        set
    }

    companion object {
        private const val DONE_LIMIT = 8

        /** A hidden department takes its goals, projects and tasks with it. A hidden agent's tasks stay: they belong to the department. */
        fun of(s: OrgState, settings: MapSettings = MapSettings()): MapGraph {
            fun shown(department: String?) = "department:$department" !in settings.hidden
            val nodes = mutableListOf<MapNode>()
            val links = mutableListOf<MapLink>()
            val index = mutableMapOf<String, Int>()
            fun add(kind: NodeKind, ref: String, label: String, dept: String, status: TaskStatus? = null, progress: Float = 0f) {
                val id = (if (kind == NodeKind.CORE) "agent" else kind.name.lowercase()) + ":$ref"   // still an agent to everything else
                if (id in index) return
                index[id] = nodes.size
                nodes += MapNode(id, kind, ref, label, dept, status, progress)
            }
            fun link(a: String, b: String): Boolean {
                links += MapLink(index[a] ?: return false, index[b] ?: return false)
                return true
            }
            s.departments.filter { shown(it.id) }.forEach { add(NodeKind.DEPARTMENT, it.id, it.name, it.id) }
            s.agents.filter { !settings.hides(it.id, s) }.forEach { a ->
                val homes = s.departments.filter { a.id in it.agents && shown(it.id) }
                // The coordinator belongs to no single department, so it has no department colour.
                if (a.id == s.coordinator) add(NodeKind.CORE, a.id, a.name, "") else add(NodeKind.AGENT, a.id, a.name, homes.firstOrNull()?.id.orEmpty())
                homes.forEach { link("agent:${a.id}", "department:${it.id}") }
            }
            s.coordinator?.let { lead -> s.watched().forEach { link("agent:$lead", "agent:${it.id}") } }
            s.projects.filter { shown(it.department) }.forEach { add(NodeKind.PROJECT, it.id, it.title, it.department); link("project:${it.id}", "department:${it.department}") }
            s.goals.filter { it.status == GoalStatus.ACTIVE && shown(it.department) }.forEach {
                val (done, total) = Insights.progress(it, s)
                add(NodeKind.GOAL, it.id, it.title, it.department.orEmpty(), progress = if (total == 0) 0f else done.toFloat() / total)
                link("goal:${it.id}", "department:${it.department}")
            }
            val tasks = s.tasks.filter { shown(it.department) }
            (tasks.filter { it.status != TaskStatus.DONE } + Insights.column(TaskStatus.DONE, tasks, DONE_LIMIT)).forEach { t ->
                val me = "task:${t.id}"
                add(NodeKind.TASK, t.id, t.title, t.department.orEmpty(), t.status)
                val goal = link(me, "goal:${t.goal}")
                val project = link(me, "project:${t.project}")
                if (!goal && !project) link(me, "department:${t.department}")
                link(me, "agent:${t.owner}")   // The owner has most tasks, so only agents get a line
            }
            return MapGraph(nodes, links)
        }
    }
}

/** A force layout: links pull, blocks push apart. The same graph always settles into the same picture. */
class MapLayout(val graph: MapGraph, old: MapLayout? = null) {
    private val n = graph.nodes.size
    val x = DoubleArray(n)
    val y = DoubleArray(n)
    private val vx = DoubleArray(n)
    private val vy = DoubleArray(n)
    private val degree = DoubleArray(n)
    var heat = 1.0
        private set
    var held: Int? = null
    /** Width over height of the space to fill. */
    var aspect: Double = old?.aspect ?: 1.0
    /** Size of a department's name next to its block; larger on small screens. */
    private val nameScale = 1.9
    var settings: MapSettings = old?.settings ?: MapSettings()
    val settled: Boolean get() = heat < 0.004 && held == null

    init {
        graph.links.forEach { degree[it.a]++; degree[it.b]++ }
        val known = old?.graph?.nodes?.withIndex()?.associate { (i, node) -> node.id to (old.x[i] to old.y[i]) }.orEmpty()
        val depts = graph.nodes.filter { it.kind == NodeKind.DEPARTMENT }.map { it.ref }
        graph.nodes.forEachIndexed { i, node ->
            val p = (if (node.kind == NodeKind.CORE) 0.0 to 0.0 else known[node.id]) ?: run {
                val h = (PixelFace.hash(node.id) % 6283u).toInt() / 1000.0
                val d = depts.indexOf(node.department)
                val home = known["department:${node.department}"]
                    ?: if (d < 0) 0.0 to 0.0 else (2 * PI * d / depts.size).let { cos(it) * 150 to sin(it) * 150 }
                val r = if (node.kind == NodeKind.DEPARTMENT) 0.0 else 34.0
                home.first + cos(h) * r to home.second + sin(h) * r
            }
            x[i] = p.first; y[i] = p.second
        }
        if (known.isNotEmpty()) heat = if (known.size == n && graph.nodes.all { it.id in known }) 0.05 else 0.35
    }

    fun warm(h: Double = 0.3) { heat = max(heat, h) }

    fun move(i: Int, toX: Double, toY: Double) { x[i] = toX; y[i] = toY; vx[i] = 0.0; vy[i] = 0.0 }

    fun step() {
        val nodes = graph.nodes
        val weight = nodes.map { settings[it.kind] }
        val push = weight.map { (130 + 66 * it.mass) * settings.repel }
        for (i in 0 until n) for (j in i + 1 until n) {
            var dx = x[j] - x[i]
            var dy = y[j] - y[i]
            if (dx == 0.0 && dy == 0.0) { dx = 0.1 * (j - i); dy = 0.1 }
            val d2 = max(dx * dx + dy * dy, 60.0)
            if (d2 >= 250_000) continue
            val f = heat / d2
            val pi = push[i]
            val pj = push[j]
            vx[i] -= dx * f * pj; vy[i] -= dy * f * pj
            vx[j] += dx * f * pi; vy[j] += dy * f * pi
            val gap = nodes[i].kind.radius + nodes[j].kind.radius + 7
            val d = sqrt(d2)
            if (d < gap) {   // blocks never overlap
                val o = (gap - d) / d * 0.25
                vx[i] -= dx * o; vy[i] -= dy * o
                vx[j] += dx * o; vy[j] += dy * o
            }
        }
        // Keep blocks off the department names.
        for (d in 0 until n) if (nodes[d].kind == NodeKind.DEPARTMENT) for (i in 0 until n) {
            if (i == d) continue
            val dx = x[i] - x[d]
            val dy = y[i] - (y[d] + nodes[d].kind.radius + 13 * nameScale)
            val ox = nodes[d].label.length * 4.8 * nameScale + nodes[i].kind.radius + 3 - abs(dx)
            val oy = 10 * nameScale + nodes[i].kind.radius - abs(dy)
            if (ox <= 0 || oy <= 0) continue
            if (ox < oy) vx[i] += (if (dx < 0) -ox else ox) * 0.3 else vy[i] += (if (dy < 0) -oy else oy) * 0.3
        }
        for (l in graph.links) {
            val lead = nodes[l.a].kind == NodeKind.CORE
            val owner = nodes[l.a].kind == NodeKind.TASK && (nodes[l.b].kind == NodeKind.AGENT || nodes[l.b].kind == NodeKind.CORE)
            val rest = if (lead) 150.0 else if (owner) 100.0 else if (nodes[l.a].kind == NodeKind.TASK) 42.0 else 88.0
            val dx = x[l.b] + vx[l.b] - x[l.a] - vx[l.a]
            val dy = y[l.b] + vy[l.b] - y[l.a] - vy[l.a]
            val d = max(sqrt(dx * dx + dy * dy), 0.1)
            val loose = if (owner) 0.25 else if (lead) 0.5 else 1.0
            val f = (d - rest * settings.length) / d * min(1.0, heat * loose * settings.link / min(degree[l.a], degree[l.b]))
            // The lighter end does most of the moving.
            val wa = (1 + weight[l.a].mass) * degree[l.a]
            val wb = (1 + weight[l.b].mass) * degree[l.b]
            val share = wa / (wa + wb)
            vx[l.b] -= dx * f * share; vy[l.b] -= dy * f * share
            vx[l.a] += dx * f * (1 - share); vy[l.a] += dy * f * (1 - share)
        }
        val k = aspect.coerceIn(0.4, 2.5)
        for (i in 0 until n) {
            val g = 0.05 * settings.pull * weight[i].gravity * heat
            vx[i] = (vx[i] - x[i] * g / k) * 0.6
            vy[i] = (vy[i] - y[i] * g * k) * 0.6
            if (i == held) { vx[i] = 0.0; vy[i] = 0.0; continue }
            // The coordinator is the one fixed point: let go of it and it returns to the middle.
            if (nodes[i].kind == NodeKind.CORE) { vx[i] = 0.0; vy[i] = 0.0; x[i] *= 0.86; y[i] *= 0.86; continue }
            x[i] += vx[i]; y[i] += vy[i]
        }
        heat += ((if (held == null) 0.0 else 0.3) - heat) * 0.028
    }

    fun settle() { repeat(600) { if (!settled) step() } }

    /** The block under a point, with at least `reach` of room around small ones. */
    fun hit(px: Double, py: Double, reach: Double): Int? = (0 until n)
        .map { it to max(abs(x[it] - px), abs(y[it] - py)) - graph.nodes[it].kind.radius }
        .filter { it.second <= reach }.minByOrNull { it.second }?.first
}
