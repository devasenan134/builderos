package cc.craftingtable.builderos

import android.Manifest
import android.content.Intent
import android.os.Build
import android.os.Bundle
import androidx.activity.result.contract.ActivityResultContracts
import androidx.compose.runtime.mutableIntStateOf
import androidx.activity.ComponentActivity
import androidx.compose.runtime.LaunchedEffect
import androidx.lifecycle.Lifecycle
import androidx.lifecycle.compose.LocalLifecycleOwner
import androidx.lifecycle.repeatOnLifecycle
import androidx.activity.SystemBarStyle
import androidx.activity.compose.BackHandler
import androidx.activity.compose.setContent
import androidx.activity.enableEdgeToEdge
import androidx.activity.viewModels
import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.horizontalScroll
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ExperimentalLayoutApi
import androidx.compose.foundation.layout.FlowRow
import androidx.compose.foundation.layout.PaddingValues
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.consumeWindowInsets
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.lazy.LazyColumn
import androidx.compose.foundation.lazy.items
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.Add
import androidx.compose.material.icons.filled.Home
import androidx.compose.material.icons.filled.List
import androidx.compose.material.icons.filled.Person
import androidx.compose.material.icons.filled.Refresh
import androidx.compose.material.icons.filled.Settings
import androidx.compose.material.icons.filled.Star
import androidx.compose.material3.Badge
import androidx.compose.material3.BadgedBox
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.FloatingActionButton
import androidx.compose.material3.Icon
import androidx.compose.material3.IconButton
import androidx.compose.material3.NavigationBar
import androidx.compose.material3.NavigationBarItem
import androidx.compose.material3.NavigationBarItemDefaults
import androidx.compose.material3.Scaffold
import androidx.compose.material3.Text
import androidx.compose.material3.TopAppBar
import androidx.compose.material3.TopAppBarDefaults
import androidx.compose.runtime.Composable
import androidx.compose.runtime.collectAsState
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.graphics.vector.ImageVector
import androidx.compose.ui.graphics.vector.addPathNodes
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import java.time.LocalDate
import java.time.format.DateTimeFormatter
import java.time.OffsetDateTime

/** Three nodes joined to a centre; the core icon set has nothing like it. */
private val Hub: ImageVector = ImageVector.Builder("Hub", 24.dp, 24.dp, 24f, 24f).addPath(
    addPathNodes("M12 9a3 3 0 1 0 0 6a3 3 0 1 0 0-6zM12 1.5a2.3 2.3 0 1 0 0 4.6a2.3 2.3 0 1 0 0-4.6zM4.5 16a2.3 2.3 0 1 0 0 4.6a2.3 2.3 0 1 0 0-4.6zM19.5 16a2.3 2.3 0 1 0 0 4.6a2.3 2.3 0 1 0 0-4.6zM11.3 5h1.4v5h-1.4zM5.4 16.9l5-3.4l.8 1.1l-5 3.4zM18.6 16.9l-5-3.4l-.8 1.1l5 3.4z"),
    fill = SolidColor(Color.Black),
).build()

enum class Tab(val label: String, val icon: ImageVector) {
    MAP("Map", Hub), HOME("Today", Icons.Filled.Home), BOARD("Board", Icons.Filled.List), GOALS("Goals", Icons.Filled.Star), ORG("Agents", Icons.Filled.Person)
}

class MainActivity : ComponentActivity() {
    private val vm: AppViewModel by viewModels()
    /** Counts taps on a notification, each of which opens Today. */
    private var today by mutableIntStateOf(0)
    private val askToNotify = registerForActivityResult(ActivityResultContracts.RequestPermission()) {}

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.getBooleanExtra(TODAY, false)) today++
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val dark = SystemBarStyle.dark(android.graphics.Color.TRANSPARENT)   // light icons: the app is always dark
        enableEdgeToEdge(dark, dark)
        if (savedInstanceState == null) {
            if (intent.getBooleanExtra(TODAY, false)) today++
            if (Build.VERSION.SDK_INT >= 33) askToNotify.launch(Manifest.permission.POST_NOTIFICATIONS)
        }
        NeedsWorker.schedule(this)
        setContent { BuilderTheme { App(vm, today) } }
    }

    companion object { const val TODAY = "today" }
}

/** null = closed, TaskItem? inside = edit that task or create a new one. */
private data class EditorTarget(val task: TaskItem?)

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun App(vm: AppViewModel, today: Int = 0) {
    val ui by vm.ui.collectAsState()
    var tab by rememberSaveable { mutableStateOf(Tab.MAP) }
    var editing by remember { mutableStateOf<EditorTarget?>(null) }
    var settings by rememberSaveable { mutableStateOf(false) }
    var feed by rememberSaveable { mutableStateOf(false) }      // the whole activity feed, opened from Today
    LaunchedEffect(today) { if (today > 0) { tab = Tab.HOME; settings = false; feed = false } }
    BackHandler(enabled = feed && tab == Tab.HOME) { feed = false }
    BackHandler(enabled = settings) { settings = false }
    val life = LocalLifecycleOwner.current
    LaunchedEffect(life, ui.config) { life.repeatOnLifecycle(Lifecycle.State.STARTED) { vm.watchLive() } }

    Scaffold(
        containerColor = C.bg,
        topBar = {
            TopAppBar(
                title = { Text("BuilderOS", fontSize = 17.sp, fontWeight = FontWeight.SemiBold) },
                actions = {
                    IconButton(onClick = { vm.refresh() }) { Icon(Icons.Filled.Refresh, "Refresh", tint = C.muted) }
                    IconButton(onClick = { settings = true }) { Icon(Icons.Filled.Settings, "Settings", tint = C.muted) }
                },
                colors = TopAppBarDefaults.topAppBarColors(containerColor = C.bg, titleContentColor = C.text),
            )
        },
        bottomBar = {
            NavigationBar(containerColor = C.bar) {
                Tab.entries.forEach { t ->
                    NavigationBarItem(
                        selected = !settings && tab == t, onClick = { tab = t; settings = false; feed = false }, icon = {
                            BadgedBox(badge = { if (t == Tab.HOME && ui.org.needs.isNotEmpty()) Badge(containerColor = C.amber, contentColor = C.bar) { Text("${ui.org.needs.size}") } }) { Icon(t.icon, t.label) }
                        }, label = { Text(t.label) },
                        colors = NavigationBarItemDefaults.colors(
                            selectedIconColor = C.text, selectedTextColor = C.text, indicatorColor = C.raised,
                            unselectedIconColor = C.faint, unselectedTextColor = C.faint,
                        ),
                    )
                }
            }
        },
        floatingActionButton = {
            if (!settings && ((tab == Tab.MAP && !vm.map.menu) || (tab == Tab.HOME && !feed) || tab == Tab.BOARD)) {
                FloatingActionButton(onClick = { editing = EditorTarget(null) }, containerColor = C.text, contentColor = C.bar, shape = RoundedCornerShape(16.dp)) {
                    Icon(Icons.Filled.Add, "New task")
                }
            }
        },
    ) { pad ->
        Column(Modifier.padding(pad).consumeWindowInsets(pad).imePadding().fillMaxSize()) {
            (ui.update as? UpdateState.Available)?.takeIf { !settings }?.let {
                Banner("BuilderOS ${it.release.version} is available", "Update", C.accent) { settings = true }
            }
            ui.error?.let { Banner(it, "Settings", C.amber) { settings = true } }
            val open = { t: TaskItem -> editing = EditorTarget(t) }
            if (settings) SettingsScreen(ui, vm) else when (tab) {
                Tab.MAP -> MapScreen(ui, vm.map, open)
                Tab.HOME -> if (feed) ActivityScreen(ui, open) else HomeScreen(ui, vm, open) { feed = true }
                Tab.BOARD -> BoardScreen(ui, open, vm::move)
                Tab.GOALS -> GoalsScreen(ui)
                Tab.ORG -> OrgScreen(ui)
            }
        }
    }

    editing?.let { target -> TaskEditorSheet(ui, target.task, vm, onClose = { editing = null }) }
}

@Composable
private fun Banner(text: String, action: String, color: androidx.compose.ui.graphics.Color, onClick: () -> Unit) {
    Row(
        Modifier.fillMaxWidth().padding(horizontal = 16.dp, vertical = 4.dp).clip(RoundedCornerShape(12.dp))
            .background(color.copy(alpha = 0.1f)).clickable(onClick = onClick).padding(horizontal = 14.dp, vertical = 10.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Text(text, fontSize = 13.sp, color = color, modifier = Modifier.weight(1f), maxLines = 2, overflow = TextOverflow.Ellipsis)
        Text(action, fontSize = 13.sp, fontWeight = FontWeight.SemiBold, color = color)
    }
}

private val listPadding = PaddingValues(start = 16.dp, end = 16.dp, top = 8.dp, bottom = 96.dp)

@Composable
fun HomeScreen(ui: UiState, vm: AppViewModel, open: (TaskItem) -> Unit, seeAll: () -> Unit) {
    val s = ui.org
    val openTasks = s.tasks.filter { it.status != TaskStatus.DONE }
    val goals = s.goals.filter { it.status == GoalStatus.ACTIVE }
    LazyColumn(contentPadding = listPadding, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item {
            Column {
                Text(LocalDate.now().format(DateTimeFormatter.ofPattern("EEEE, MMMM d")), fontSize = 28.sp, fontWeight = FontWeight.Light, color = C.text)
                Text(ui.loaded?.let { "Synced ${Insights.relative(it.toString(), OffsetDateTime.now())}" } ?: "Connecting…",
                    fontSize = 12.sp, color = C.faint)
            }
        }
        item { NeedsYouCard(ui, vm, open) }
        item { ActivityCard(ui, open, seeAll) }
        item {
            Row(Modifier.fillMaxWidth(), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                StatTile(openTasks.size, "Open", Modifier.weight(1f))
                StatTile(openTasks.count { it.status == TaskStatus.BLOCKED }, "Blocked", Modifier.weight(1f))
                StatTile(Insights.doneSince(s, OffsetDateTime.now().minusDays(7)), "Done 7d", Modifier.weight(1f))
            }
        }
        item {
            Card(title = "Goals", subtitle = "${goals.size} active") {
                if (goals.isEmpty()) Empty("No goals yet.")
                goals.forEach { GoalRow(s, it) }
            }
        }
        item {
            Card(title = "Moving", subtitle = "commits in 2 weeks") {
                val m = Insights.moving(s)
                if (m.isEmpty()) Empty("No recent commits.")
                m.forEach { ProjectRow(it) }
            }
        }
        item {
            Card(title = "Stalled", subtitle = "2–8 weeks quiet") {
                val st = Insights.stalled(s)
                if (st.isEmpty()) Empty("Nothing stalled.")
                st.forEach { ProjectRow(it) }
            }
        }
    }
}

@Composable
fun TaskRow(ui: UiState, t: TaskItem, onClick: () -> Unit) {
    Row(Modifier.fillMaxWidth().clickable(onClick = onClick).padding(vertical = 8.dp), verticalAlignment = Alignment.CenterVertically) {
        Dot(C.department(t.department)); Spacer(Modifier.width(10.dp))
        Text(t.title, fontSize = 14.sp, color = C.text, maxLines = 1, overflow = TextOverflow.Ellipsis, modifier = Modifier.weight(1f))
        Spacer(Modifier.width(8.dp))
        when {
            t.status == TaskStatus.BLOCKED -> Pill("Blocked", C.red)
            Insights.isOverdue(t, ui.today) -> Pill("Overdue", C.amber)
            t.status == TaskStatus.DOING -> Pill("Doing", C.accent)
        }
        if (t.owner != ui.org.owner.id) {
            Spacer(Modifier.width(8.dp))
            Text(ui.org.ownerName(t.owner), fontSize = 12.sp, color = C.faint)
        }
    }
}

@Composable
fun GoalRow(s: OrgState, g: Goal) {
    val (done, total) = Insights.progress(g, s)
    Column(Modifier.padding(vertical = 8.dp)) {
        Row {
            Text(g.title, fontSize = 14.sp, color = C.text, modifier = Modifier.weight(1f), maxLines = 1, overflow = TextOverflow.Ellipsis)
            Text("$done/$total" + (g.target?.let { " · $it" } ?: ""), fontSize = 12.sp, color = C.faint)
        }
        Spacer(Modifier.height(7.dp))
        ProgressBar(if (total == 0) 0f else done.toFloat() / total, C.department(g.department))
    }
}

@Composable
fun ProjectRow(p: Project) {
    Row(Modifier.fillMaxWidth().padding(vertical = 7.dp)) {
        Box(Modifier.padding(top = 6.dp)) { Dot(C.department(p.department)) }
        Spacer(Modifier.width(10.dp))
        Column(Modifier.weight(1f)) {
            Text(p.title, fontSize = 14.sp, color = C.text)
            if (p.hasNextStep) Text("Next: ${p.next}", fontSize = 12.sp, color = C.muted, maxLines = 1, overflow = TextOverflow.Ellipsis)
        }
        p.days?.let { Text(Dates.ago(it), fontSize = 12.sp, color = C.faint) }
    }
}

@OptIn(ExperimentalLayoutApi::class)
@Composable
fun BoardScreen(ui: UiState, open: (TaskItem) -> Unit, move: (String, TaskStatus) -> Unit) {
    var status by rememberSaveable { mutableStateOf(TaskStatus.TODO) }
    var dept by rememberSaveable { mutableStateOf("") }
    val s = ui.org
    val shown = s.tasks.filter { dept.isEmpty() || it.department == dept }
    Column(Modifier.fillMaxSize()) {
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp, vertical = 8.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            TaskStatus.entries.forEach { st ->
                val n = shown.count { it.status == st }
                Chip("${st.label}  $n", selected = status == st, color = C.status(st)) { status = st }
            }
        }
        Row(Modifier.horizontalScroll(rememberScrollState()).padding(horizontal = 16.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            Chip("All", selected = dept.isEmpty()) { dept = "" }
            s.departments.forEach { d -> Chip(d.name, selected = dept == d.id, color = C.department(d.id)) { dept = d.id } }
        }
        val items = Insights.column(status, shown)
        LazyColumn(contentPadding = listPadding, verticalArrangement = Arrangement.spacedBy(10.dp)) {
            if (items.isEmpty()) item { Empty("No ${status.label.lowercase()} tasks.") }
            items(items, key = { it.id }) { t ->
                var menu by remember { mutableStateOf(false) }
                Box {
                    Column(
                        Modifier.fillMaxWidth().clip(RoundedCornerShape(14.dp)).background(C.raised).clickable { open(t) }.padding(14.dp),
                        verticalArrangement = Arrangement.spacedBy(9.dp),
                    ) {
                        Text(t.title, fontSize = 14.sp, color = C.text)
                        FlowRow(horizontalArrangement = Arrangement.spacedBy(6.dp), verticalArrangement = Arrangement.spacedBy(6.dp)) {
                            s.department(t.department)?.let { Pill(it.name, C.department(it.id), filled = true) }
                            s.project(t.project)?.let { Pill(it.title) }
                            t.due?.let { Pill(Dates.short(it, ui.today), if (Insights.isOverdue(t, ui.today)) C.amber else C.muted) }
                        }
                        Row(verticalAlignment = Alignment.CenterVertically) {
                            Avatar(s.ownerName(t.owner), C.department(t.department)); Spacer(Modifier.width(6.dp))
                            Text(s.ownerName(t.owner), fontSize = 12.sp, color = C.muted, modifier = Modifier.weight(1f))
                            Text("Move", fontSize = 12.sp, fontWeight = FontWeight.Medium, color = C.accent,
                                modifier = Modifier.clip(CircleShape).clickable { menu = true }.padding(horizontal = 8.dp, vertical = 4.dp))
                        }
                    }
                    DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                        TaskStatus.entries.filter { it != t.status }.forEach { st ->
                            DropdownMenuItem(text = { Text(st.label) }, onClick = { menu = false; move(t.id, st) })
                        }
                    }
                }
            }
        }
    }
}

@Composable
fun Chip(text: String, selected: Boolean, color: androidx.compose.ui.graphics.Color = C.muted, onClick: () -> Unit) {
    Row(
        Modifier.clip(RoundedCornerShape(8.dp)).background(if (selected) C.raised else C.bg).clickable(onClick = onClick)
            .padding(horizontal = 12.dp, vertical = 7.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Dot(color, 6); Spacer(Modifier.width(6.dp))
        Text(text, fontSize = 12.sp, fontWeight = FontWeight.Medium, color = if (selected) C.text else C.muted)
    }
}

@Composable
fun GoalsScreen(ui: UiState) {
    val s = ui.org
    LazyColumn(contentPadding = listPadding, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item { PageTitle("Goals", "Progress counts the finished tasks linked to each goal") }
        items(s.departments, key = { it.id }) { d ->
            val goals = s.goals.filter { it.department == d.id && it.status != GoalStatus.DROPPED }
            DepartmentCard(d) {
                if (goals.isEmpty()) Empty("No goals.")
                goals.forEach { GoalRow(s, it) }
            }
        }
    }
}

@Composable
fun OrgScreen(ui: UiState) {
    val s = ui.org
    LazyColumn(contentPadding = listPadding, verticalArrangement = Arrangement.spacedBy(14.dp)) {
        item { PageTitle("Agents", "Who does what, and where they run") }
        items(s.departments, key = { it.id }) { d ->
            DepartmentCard(d) {
                d.agents.mapNotNull { s.agent(it) }.forEach { a ->
                    Row(Modifier.padding(vertical = 6.dp), verticalAlignment = Alignment.CenterVertically) {
                        Avatar(a.name, C.department(d.id), 34); Spacer(Modifier.width(12.dp))
                        Column(Modifier.weight(1f)) {
                            Row(verticalAlignment = Alignment.CenterVertically) {
                                Text(a.name, fontSize = 14.sp, fontWeight = FontWeight.Medium, color = C.text)
                                Spacer(Modifier.width(6.dp)); Pill(if (a.platform == "orca") "Orca" else "Hermes")
                                Spacer(Modifier.width(6.dp)); LiveBadge(ui.live.state(a.id))
                            }
                            Text(a.machines, fontSize = 12.sp, color = C.muted)
                        }
                    }
                }
                Text(d.owns.joinToString(" · "), fontSize = 12.sp, lineHeight = 17.sp, color = C.faint, modifier = Modifier.padding(vertical = 6.dp))
                s.projects.filter { it.department == d.id }.forEach { ProjectRow(it) }
                val n = s.tasks.count { it.department == d.id && it.status != TaskStatus.DONE }
                Text("$n open task${if (n == 1) "" else "s"}", fontSize = 12.sp, color = C.accent, modifier = Modifier.padding(top = 6.dp))
            }
        }
    }
}

@Composable
fun DepartmentCard(d: Department, content: @Composable () -> Unit) {
    val c = C.department(d.id)
    Card {
        Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(bottom = 10.dp)) {
            Box(Modifier.clip(RoundedCornerShape(3.dp)).background(c).padding(7.dp))
            Spacer(Modifier.width(10.dp))
            Text(d.name, fontSize = 17.sp, color = C.text)
        }
        content()
    }
}
