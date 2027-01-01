package cc.craftingtable.builderos

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.imePadding
import androidx.compose.foundation.layout.navigationBarsPadding
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.rememberScrollState
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.verticalScroll
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.ExperimentalMaterial3Api
import androidx.compose.material3.ModalBottomSheet
import androidx.compose.material3.OutlinedTextField
import androidx.compose.material3.OutlinedTextFieldDefaults
import androidx.compose.material3.Text
import androidx.compose.material3.TextButton
import androidx.compose.material3.rememberModalBottomSheetState
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.input.PasswordVisualTransformation
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch

@OptIn(ExperimentalMaterial3Api::class)
@Composable
fun TaskEditorSheet(ui: UiState, task: TaskItem?, vm: AppViewModel, onClose: () -> Unit) {
    val s = ui.org
    var d by remember { mutableStateOf(task?.let { TaskDraft.of(it) } ?: TaskDraft(owner = s.owner.id)) }
    var error by remember { mutableStateOf<String?>(null) }
    var saving by remember { mutableStateOf(false) }
    val scope = rememberCoroutineScope()
    val sheet = rememberModalBottomSheetState(skipPartiallyExpanded = true)

    fun submit(work: suspend (Api) -> Unit) {
        saving = true
        scope.launch {
            error = vm.perform(work)
            saving = false
            if (error == null) onClose()
        }
    }

    ModalBottomSheet(onDismissRequest = onClose, sheetState = sheet, containerColor = C.card) {
        Column(
            Modifier.padding(horizontal = 20.dp).verticalScroll(rememberScrollState()).imePadding().navigationBarsPadding(),
            verticalArrangement = Arrangement.spacedBy(12.dp),
        ) {
            Text(if (task == null) "New task" else "Edit task", fontSize = 22.sp, fontWeight = FontWeight.Light, color = C.text)
            Input("Title", d.title) { d = d.copy(title = it) }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Select("Status", d.status.label, TaskStatus.entries.map { it.label to it.wire }, Modifier.weight(1f)) { w ->
                    d = d.copy(status = TaskStatus.entries.first { it.wire == w })
                }
                Select("Owner", s.ownerName(d.owner.ifEmpty { null }),
                    listOf("Unassigned" to "", s.owner.name to s.owner.id) + s.agents.map { it.name to it.id }, Modifier.weight(1f)) { d = d.copy(owner = it) }
            }
            Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                Select("Department", s.department(d.department)?.name ?: "—",
                    listOf("—" to "") + s.departments.map { it.name to it.id }, Modifier.weight(1f)) { dep ->
                    val p = s.project(d.project)
                    val g = s.goals.firstOrNull { it.id == d.goal }
                    d = d.copy(department = dep,
                        project = if (p != null && dep.isNotEmpty() && p.department != dep) "" else d.project,
                        goal = if (g != null && dep.isNotEmpty() && g.department != dep) "" else d.goal)
                }
                Input("Due (YYYY-MM-DD)", d.due, Modifier.weight(1f)) { d = d.copy(due = it.trim()) }
            }
            Select("Project", s.project(d.project)?.title ?: "—",
                listOf("—" to "") + s.projects.filter { d.department.isEmpty() || it.department == d.department }.map { it.title to it.id }) {
                d = d.copy(project = it)
            }
            Select("Goal", s.goals.firstOrNull { it.id == d.goal }?.title ?: "—",
                listOf("—" to "") + s.goals.filter { it.status == GoalStatus.ACTIVE && (d.department.isEmpty() || it.department == d.department) }
                    .map { it.title to it.id }) { d = d.copy(goal = it) }
            Input("Notes", d.notes, minLines = 5) { d = d.copy(notes = it) }
            task?.let {
                Text("${it.id} · updated ${Insights.relative(it.updated, java.time.OffsetDateTime.now())} by ${s.ownerName(it.updatedBy)}",
                    fontSize = 11.sp, color = C.faint)
            }
            error?.let { Text(it, fontSize = 12.sp, color = C.red) }
            Row(verticalAlignment = Alignment.CenterVertically, modifier = Modifier.padding(bottom = 16.dp)) {
                if (task != null) TextButton(onClick = { submit { it.archiveTask(task.id) } }) { Text("Archive", color = C.red) }
                Spacer(Modifier.weight(1f))
                TextButton(onClick = onClose) { Text("Cancel", color = C.muted) }
                Spacer(Modifier.width(6.dp))
                Text(if (saving) "Saving…" else "Save", fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = C.bar,
                    modifier = Modifier.clip(RoundedCornerShape(10.dp)).background(C.text).clickable(enabled = !saving) {
                        submit { api -> if (task == null) api.createTask(d) else api.updateTask(task.id, d) }
                    }.padding(horizontal = 18.dp, vertical = 9.dp))
            }
        }
    }
}

@Composable
private fun Input(label: String, value: String, modifier: Modifier = Modifier.fillMaxWidth(), minLines: Int = 1,
                  secret: Boolean = false, onChange: (String) -> Unit) {
    OutlinedTextField(
        value, onChange, label = { Text(label) }, modifier = modifier.heightIn(min = 56.dp), minLines = minLines,
        singleLine = minLines == 1, shape = RoundedCornerShape(12.dp),
        visualTransformation = if (secret) PasswordVisualTransformation() else androidx.compose.ui.text.input.VisualTransformation.None,
        colors = OutlinedTextFieldDefaults.colors(
            focusedBorderColor = C.accent, unfocusedBorderColor = C.lineStrong, focusedLabelColor = C.accent,
            unfocusedLabelColor = C.muted, focusedContainerColor = C.bg, unfocusedContainerColor = C.bg,
        ),
    )
}

@Composable
private fun Select(label: String, shown: String, options: List<Pair<String, String>>, modifier: Modifier = Modifier.fillMaxWidth(),
                   onPick: (String) -> Unit) {
    var open by remember { mutableStateOf(false) }
    Box(modifier) {
        Column(
            Modifier.fillMaxWidth().clip(RoundedCornerShape(12.dp)).background(C.bg).clickable { open = true }
                .padding(horizontal = 14.dp, vertical = 9.dp)
        ) {
            Text(label, fontSize = 11.sp, color = C.muted)
            Text(shown, fontSize = 15.sp, color = C.text, maxLines = 1)
        }
        DropdownMenu(expanded = open, onDismissRequest = { open = false }) {
            options.forEach { (name, value) -> DropdownMenuItem(text = { Text(name) }, onClick = { open = false; onPick(value) }) }
        }
    }
}

@Composable
fun SettingsScreen(ui: UiState, vm: AppViewModel) {
    var url by remember { mutableStateOf(ui.config.baseUrl) }
    var id by remember { mutableStateOf(ui.config.accessClientId) }
    var secret by remember { mutableStateOf(ui.config.accessClientSecret) }
    var saved by remember { mutableStateOf(false) }
    Column(
        Modifier.fillMaxWidth().verticalScroll(rememberScrollState()).imePadding().padding(16.dp),
        verticalArrangement = Arrangement.spacedBy(14.dp),
    ) {
        PageTitle("Settings")
        Card(title = "Updates", subtitle = "Version ${BuildConfig.VERSION_NAME}") {
            val u = ui.update
            val (text, color) = when (u) {
                UpdateState.Idle -> "Not checked yet" to C.muted
                UpdateState.Checking -> "Asking GitHub" to C.muted
                UpdateState.UpToDate -> "You have the latest version" to C.green
                is UpdateState.Available -> "Version ${u.release.version} is available" to C.accent
                is UpdateState.Failed -> u.why to C.amber
            }
            Text(text, fontSize = 14.sp, color = color)
            if (u is UpdateState.Available) {
                u.release.body?.takeIf { it.isNotBlank() }?.let { Text(it, fontSize = 12.sp, color = C.muted, modifier = Modifier.padding(top = 10.dp)) }
                PillButton(if (u.downloading) "Downloading…" else "Download and install", !u.downloading) { vm.installUpdate() }
            } else PillButton("Check for updates", u != UpdateState.Checking) { vm.checkForUpdate() }
        }
        Card(title = "Server", subtitle = if (ui.error == null) "Connected" else "Not connected") {
            Column(verticalArrangement = Arrangement.spacedBy(10.dp)) {
                Input("Address", url) { url = it.trim(); saved = false }
                Input("Access client ID", id) { id = it.trim(); saved = false }
                Input("Access client secret", secret, secret = true) { secret = it.trim(); saved = false }
                PillButton(if (saved) "Saved" else "Save", !saved) { vm.saveConfig(ServerConfig(url, id, secret)); saved = true }
            }
        }
    }
}

@Composable
private fun PillButton(text: String, enabled: Boolean, onClick: () -> Unit) = Text(
    text, fontSize = 14.sp, fontWeight = FontWeight.SemiBold, color = C.bar,
    modifier = Modifier.padding(top = 12.dp).clip(RoundedCornerShape(10.dp)).background(if (enabled) C.text else C.muted)
        .clickable(enabled = enabled, onClick = onClick).padding(horizontal = 18.dp, vertical = 11.dp),
)
