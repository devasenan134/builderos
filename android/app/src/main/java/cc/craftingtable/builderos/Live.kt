package cc.craftingtable.builderos

import kotlinx.serialization.Serializable

/** A session an agent is in right now, as reported by reporter/live.py on each machine. */
@Serializable
data class LiveSession(
    val agent: String? = null, val project: String? = null, val state: String = "ready",
    val permanent: Boolean = false, val app: String = "hermes", val machine: String = "mac", val since: Long? = null,
) {
    val working get() = state == "working"
    val machineName get() = if (machine == "mac") "MacBook" else machine.replaceFirstChar { it.uppercase() }
    val appName get() = if (app == "claude") "Claude Code" else app.replaceFirstChar { it.uppercase() }
}

/** The coordinator's last round over every agent, machine and service, from reporter/watch.py. */
@Serializable
data class Health(val at: Long, val level: String, val issues: List<Issue> = emptyList()) {
    @Serializable
    data class Issue(val key: String, val level: String, val text: String, val agent: String? = null) {
        /** The task this is about, when it is about one ("due:t-20270101-ab12"). */
        val task get() = key.substringAfterLast(':').takeIf { it.startsWith("t-") }
    }
}

@Serializable
data class LiveReport(val sessions: List<LiveSession> = emptyList(), val machines: List<String> = emptyList(), val health: Health? = null) {
    val working get() = sessions.filter { it.working }
    /** "working", "ready", or null when the agent isn't live. */
    fun state(agent: String) = sessions.filter { it.agent == agent }.let { mine -> listOf("working", "waiting").firstOrNull { s -> mine.any { it.state == s } } ?: mine.firstOrNull()?.state }
}

data class Flow(val from: Int, val to: Int)

/** Which links glow: working ones carry moving light, standing-by ones have a steady, faint glow. Same rules as Live.swift. */
data class LiveGlow(val working: Set<Flow> = emptySet(), val ready: Set<Flow> = emptySet(), val busy: Set<Int> = emptySet()) {
    companion object {
        fun of(report: LiveReport, g: MapGraph): LiveGlow {
            val index = g.nodes.withIndex().associate { (i, n) -> n.id to i }
            val joined = g.links.toSet()
            val hot = mutableSetOf<Flow>()
            val warm = mutableSetOf<Flow>()
            val busy = mutableSetOf<Int>()
            fun light(a: Int?, b: Int?) {
                if (a != null && b != null && (MapLink(a, b) in joined || MapLink(b, a) in joined)) hot += Flow(a, b)
            }
            for (s in report.sessions) {
                val agent = index["agent:${s.agent}"]
                if (!s.working) {
                    if (agent != null) g.links.filter { it.a == agent && g.nodes[it.b].kind == NodeKind.DEPARTMENT }.forEach { warm += Flow(agent, it.b) }
                    continue
                }
                val project = index["project:${s.project}"]
                val home = (project ?: agent)?.let { index["department:${g.nodes[it].department}"] }
                light(agent, home)
                light(home, project)
                if (agent != null) {
                    busy += agent
                    g.links.filter { it.b == agent && g.nodes[it.a].status == TaskStatus.DOING }.forEach { hot += Flow(agent, it.a) }
                }
                if (project != null) busy += project
            }
            return LiveGlow(hot, warm - hot, busy)
        }
    }
}

object Dates {
    private val months = listOf("Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec")

    /** "2027-01-04" → "Jan 4", with the year only when it isn't this one. */
    fun short(day: String, today: String): String {
        val p = day.split("-").mapNotNull { it.toIntOrNull() }
        if (p.size != 3 || p[1] !in 1..12) return day
        return "${months[p[1] - 1]} ${p[2]}" + if (today.startsWith("${p[0]}")) "" else ", ${p[0]}"
    }

    fun ago(days: Int) = if (days <= 0) "today" else if (days == 1) "yesterday" else "${days}d ago"
}
