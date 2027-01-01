package cc.craftingtable.builderos

import androidx.compose.foundation.background
import androidx.compose.foundation.clickable
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.heightIn
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.foundation.text.BasicTextField
import androidx.compose.material.icons.Icons
import androidx.compose.material.icons.filled.DateRange
import androidx.compose.material.icons.filled.Warning
import androidx.compose.material3.DropdownMenu
import androidx.compose.material3.DropdownMenuItem
import androidx.compose.material3.Icon
import androidx.compose.material3.Text
import androidx.compose.runtime.Composable
import androidx.compose.runtime.getValue
import androidx.compose.runtime.key
import androidx.compose.runtime.mutableStateOf
import androidx.compose.runtime.remember
import androidx.compose.runtime.rememberCoroutineScope
import androidx.compose.runtime.saveable.rememberSaveable
import androidx.compose.runtime.setValue
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.SolidColor
import androidx.compose.ui.text.TextStyle
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import kotlinx.coroutines.launch
import java.time.LocalDate

/** The one list of things that wait for the owner, with the answer a tap away. Same as NeedsYou.swift. */
@Composable
fun NeedsYouCard(ui: UiState, vm: AppViewModel, open: (TaskItem) -> Unit) {
    val needs = ui.org.needs
    Card(title = "Needs you", subtitle = if (needs.isEmpty()) null else "${needs.size}") {
        if (needs.isEmpty()) Empty(if (ui.loaded == null) "Waiting for the server." else "Nothing needs you right now.")
        needs.forEach { n -> key(n.key) { NeedRow(ui, n, vm, open) } }
    }
}

@Composable
private fun NeedRow(ui: UiState, n: Need, vm: AppViewModel, open: (TaskItem) -> Unit) {
    val task = n.task?.let { id -> ui.org.tasks.firstOrNull { it.id == id } }
    val agent = ui.org.agent(n.agent)
    val color = if (n.level == "problem") C.red else C.amber
    var replying by rememberSaveable { mutableStateOf(false) }
    var text by rememberSaveable { mutableStateOf("") }
    var menu by remember { mutableStateOf(false) }
    var busy by remember { mutableStateOf(false) }
    var problem by remember { mutableStateOf<String?>(null) }
    val scope = rememberCoroutineScope()
    fun run(work: suspend (Api) -> Unit) {
        busy = true
        scope.launch {
            problem = vm.perform(work)
            busy = false
            if (problem == null) { replying = false; text = "" }
        }
    }
    Column(Modifier.fillMaxWidth().padding(vertical = 10.dp), verticalArrangement = Arrangement.spacedBy(10.dp)) {
        Row(Modifier.fillMaxWidth().clickable(enabled = task != null) { task?.let(open) }, verticalAlignment = Alignment.CenterVertically) {
            if (agent != null) Avatar(agent.name, C.department(ui.org.departments.firstOrNull { agent.id in it.agents }?.id), 34)
            else Box(Modifier.size(34.dp).clip(RoundedCornerShape(7.dp)).background(color.copy(alpha = 0.12f)), contentAlignment = Alignment.Center) {
                Icon(if (n.kind == "broken") Icons.Filled.Warning else Icons.Filled.DateRange, null, Modifier.size(17.dp), tint = color)
            }
            Column(Modifier.padding(start = 12.dp)) {
                Text(n.title, fontSize = 14.sp, lineHeight = 19.sp, fontWeight = FontWeight.Medium, color = C.text)
                Text(n.detail, fontSize = 12.sp, color = if (n.kind == "late" || n.level == "problem") color else C.muted)
            }
        }
        if (task != null) Row(Modifier.padding(start = 46.dp), horizontalArrangement = Arrangement.spacedBy(8.dp)) {
            if (agent != null) Small("Reply", !busy) { replying = !replying }
            else Small("Done", !busy) { run { it.setStatus(task.id, TaskStatus.DONE) } }
            Box {
                Small("Later", !busy) { menu = true }
                DropdownMenu(expanded = menu, onDismissRequest = { menu = false }) {
                    listOf("Tomorrow" to 1L, "In 3 days" to 3L, "Next week" to 7L).forEach { (label, days) ->
                        DropdownMenuItem(text = { Text(label) }, onClick = { menu = false; run { it.snooze(task.id, LocalDate.now().plusDays(days).toString()) } })
                    }
                }
            }
        }
        // Side by side, so the keyboard can never hide Send while the text is in view.
        if (replying && task != null) Row(Modifier.padding(start = 46.dp), horizontalArrangement = Arrangement.spacedBy(8.dp), verticalAlignment = Alignment.Bottom) {
            BasicTextField(text, { text = it }, Modifier.weight(1f), textStyle = TextStyle(fontSize = 15.sp, color = C.text), cursorBrush = SolidColor(C.accent), maxLines = 6,
                decorationBox = { field ->
                    Box(Modifier.fillMaxWidth().clip(RoundedCornerShape(10.dp)).background(C.bg).padding(horizontal = 12.dp, vertical = 11.dp)) {
                        if (text.isEmpty()) Text("Your answer", fontSize = 15.sp, color = C.faint)
                        field()
                    }
                })
            Small("Send", !busy && text.isNotBlank(), C.text, C.bar) { run { it.reply(task.id, text) } }
        }
        problem?.let { Text(it, fontSize = 12.sp, color = C.red) }
    }
}

@Composable
private fun Small(label: String, enabled: Boolean, back: Color = C.raised, front: Color = C.text, onClick: () -> Unit) =
    Box(Modifier.clip(RoundedCornerShape(10.dp)).background(back.copy(alpha = if (enabled) 1f else 0.4f)).clickable(enabled = enabled, onClick = onClick)
        .heightIn(min = 40.dp).padding(horizontal = 18.dp), contentAlignment = Alignment.Center) {
        Text(label, fontSize = 13.sp, fontWeight = FontWeight.Medium, color = front)
    }
