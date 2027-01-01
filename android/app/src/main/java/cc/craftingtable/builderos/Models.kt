package cc.craftingtable.builderos

import kotlinx.serialization.SerialName
import kotlinx.serialization.Serializable
import java.time.Duration
import java.time.OffsetDateTime

@Serializable
enum class TaskStatus(val label: String) {
    @SerialName("todo") TODO("To do"),
    @SerialName("doing") DOING("Doing"),
    @SerialName("blocked") BLOCKED("Blocked"),
    @SerialName("done") DONE("Done");

    val wire: String get() = name.lowercase()
}

@Serializable
enum class GoalStatus { @SerialName("active") ACTIVE, @SerialName("done") DONE, @SerialName("dropped") DROPPED }

@Serializable
data class Department(val id: String, val name: String, val agents: List<String> = emptyList(), val owns: List<String> = emptyList())

@Serializable
data class Agent(
    val id: String, val name: String, val platform: String = "", val machines: String = "",
    val departments: List<String> = emptyList(), val owns: List<String> = emptyList(), val workspace: String = "",
)

@Serializable
data class Project(
    val id: String, val title: String, val department: String = "", val status: String = "", val next: String = "",
    val path: String = "", @SerialName("last_commit") val lastCommit: String? = null, val days: Int? = null,
) {
    val hasNextStep: Boolean get() = next.isNotBlank() && next != "—" && next != "-"
}

@Serializable
data class Goal(
    val id: String, val title: String, val status: GoalStatus = GoalStatus.ACTIVE, val department: String? = null,
    val target: String? = null, val notes: String? = null, val updated: String? = null,
)

@Serializable
data class TaskItem(
    val id: String, val title: String, val status: TaskStatus = TaskStatus.TODO, val department: String? = null,
    val project: String? = null, val owner: String? = null, val goal: String? = null, val due: String? = null,
    val notes: String? = null, val created: String? = null, val updated: String? = null,
    @SerialName("updated_by") val updatedBy: String? = null, val done: String? = null,
)

/** One thing that waits for the owner, worked out by the server. Kinds: broken, waiting, blocked, late, due, stale. */
@Serializable
data class Need(val key: String, val kind: String, val level: String, val title: String, val detail: String = "", val task: String? = null, val agent: String? = null)

@Serializable
data class Owner(val id: String = "you", val name: String = "You")

@Serializable
data class OrgState(
    val departments: List<Department> = emptyList(), val agents: List<Agent> = emptyList(),
    val projects: List<Project> = emptyList(), val goals: List<Goal> = emptyList(), val tasks: List<TaskItem> = emptyList(),
    /** The agent that looks after all the others; it sits at the centre of the map. */
    val coordinator: String? = null,
    /** The person all of this is for, from ORG.md. */
    val owner: Owner = Owner(),
    /** What waits for the owner, most urgent first. */
    val needs: List<Need> = emptyList(),
    /** What everyone did in the last week, newest first. */
    val activity: List<Activity> = emptyList(),
) {
    fun department(id: String?) = departments.firstOrNull { it.id == id }
    fun agent(id: String?) = agents.firstOrNull { it.id == id }
    fun project(id: String?) = projects.firstOrNull { it.id == id }
    fun ownerName(id: String?): String = when {
        id.isNullOrEmpty() -> "Unassigned"
        id == owner.id -> owner.name
        else -> agent(id)?.name ?: id
    }
}

/** What the editor sends. Empty strings clear a field on the server. */
@Serializable
data class TaskDraft(
    val title: String = "", val status: TaskStatus = TaskStatus.TODO, val department: String = "",
    val project: String = "", val owner: String = "", val goal: String = "", val due: String = "", val notes: String = "",
) {
    companion object {
        fun of(t: TaskItem) = TaskDraft(t.title, t.status, t.department.orEmpty(), t.project.orEmpty(), t.owner.orEmpty(),
            t.goal.orEmpty(), t.due.orEmpty(), t.notes.orEmpty())
    }
}

/** Same rules as the Mac app (BuilderCore/Insights.swift). `today` is yyyy-MM-dd. */
object Insights {
    fun isOverdue(t: TaskItem, today: String) = !t.due.isNullOrEmpty() && t.status != TaskStatus.DONE && t.due < today

    fun moving(s: OrgState) = s.projects.filter { (it.days ?: Int.MAX_VALUE) <= 14 }.sortedBy { it.days }
    fun stalled(s: OrgState) = s.projects.filter { it.days != null && it.days in 15..60 }.sortedBy { it.days }

    fun progress(g: Goal, s: OrgState): Pair<Int, Int> {
        val linked = s.tasks.filter { it.goal == g.id }
        return linked.count { it.status == TaskStatus.DONE } to linked.size
    }

    fun doneSince(s: OrgState, cutoff: OffsetDateTime) =
        s.tasks.count { t -> t.done?.let { runCatching { OffsetDateTime.parse(it) }.getOrNull() }?.let { !it.isBefore(cutoff) } == true }

    fun column(status: TaskStatus, tasks: List<TaskItem>, doneLimit: Int = 20): List<TaskItem> {
        val items = tasks.filter { it.status == status }
        return if (status == TaskStatus.DONE) items.sortedByDescending { it.done ?: it.updated ?: "" }.take(doneLimit)
        else items.sortedBy { it.due ?: "9999" }
    }

    fun relative(iso: String?, now: OffsetDateTime): String {
        val d = iso?.let { runCatching { OffsetDateTime.parse(it) }.getOrNull() } ?: return ""
        val s = Duration.between(d, now).seconds
        return when {
            s < 90 -> "just now"
            s < 3600 -> "${s / 60}m ago"
            s < 86400 -> "${s / 3600}h ago"
            else -> "${s / 86400}d ago"
        }
    }
}
