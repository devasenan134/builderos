package cc.craftingtable.builderos

import kotlinx.serialization.Serializable

/** How the map behaves and what it shows. Kept on each device. Same rules as MapSettings.swift on the Mac. */
@Serializable
data class MapSettings(
    /** For everything at once; 1 is normal. */
    val pull: Double = 1.0, val repel: Double = 1.0, val link: Double = 1.0, val length: Double = 1.0,
    private val weights: Map<String, Weight> = emptyMap(),
    /** Node ids: "department:career", "agent:scout". */
    val hidden: Set<String> = emptySet(),
) {
    /** Mass pushes neighbours away and resists being pulled by links; gravity draws the block towards the middle. */
    @Serializable
    data class Weight(val mass: Double, val gravity: Double)

    operator fun get(k: NodeKind) = weights[k.name] ?: standard(k)
    fun with(k: NodeKind, w: Weight) = copy(weights = if (w == standard(k)) weights - k.name else weights + (k.name to w))

    val forcesAreStandard get() = copy(hidden = emptySet()) == MapSettings()
    fun resetForces() = MapSettings(hidden = hidden)
    fun toggle(id: String) = copy(hidden = if (id in hidden) hidden - id else hidden + id)

    /** An agent is off the map when it is hidden itself, or when every department it works in is. */
    fun hides(agent: String, s: OrgState): Boolean {
        if ("agent:$agent" in hidden) return true
        val homes = s.departments.filter { agent in it.agents }
        return agent != s.coordinator && homes.isNotEmpty() && homes.all { "department:${it.id}" in hidden }
    }

    companion object {
        val MASS = 0f..20f
        val GRAVITY = 0f..3f
        val PULL = 0f..3f
        val REPEL = 0f..3f
        val LINK = 0f..2f
        val LENGTH = 0.4f..2.5f

        /** Heaviest first: departments hold the middle, and tasks are light enough to drift to the edge. */
        fun standard(k: NodeKind) = when (k) {
            NodeKind.CORE -> Weight(20.0, 1.0)
            NodeKind.DEPARTMENT -> Weight(10.0, 1.3)
            NodeKind.AGENT -> Weight(5.0, 1.0)
            NodeKind.GOAL -> Weight(4.0, 0.9)
            NodeKind.PROJECT -> Weight(3.0, 0.8)
            NodeKind.TASK -> Weight(1.0, 0.6)
        }
    }
}
