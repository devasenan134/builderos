package cc.craftingtable.builderos

import androidx.compose.foundation.Canvas
import androidx.compose.foundation.background
import androidx.compose.foundation.border
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.ColumnScope
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.size
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.CircleShape
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.material3.MaterialTheme
import androidx.compose.material3.Text
import androidx.compose.material3.darkColorScheme
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.graphics.Brush
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.text.font.FontWeight
import androidx.compose.ui.text.style.TextOverflow
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp

/** Same palette as the Mac app (Theme.swift). */
object C {
    val bg = Color(0xFF17181B)
    val bar = Color(0xFF131417)
    val card = Color(0xFF191A1E)
    val raised = Color(0xFF202228)
    val link = Color(0xFF434853)
    val line = Color(0x12FFFFFF)
    val lineStrong = Color(0x21FFFFFF)
    val text = Color(0xFFE8EAEE)
    val muted = Color(0xFFA3A9B5)
    val faint = Color(0xFF7E8592)
    val accent = Color(0xFF8DB4FF)
    val green = Color(0xFF4ADE80)
    val amber = Color(0xFFF5B942)
    val red = Color(0xFFF0645A)

    fun department(id: String?) = when (id) {
        "engineering" -> Color(0xFF62D0C6)
        "learning" -> Color(0xFFB091E8)
        "career" -> Color(0xFF62C274)
        "production" -> Color(0xFFDD8A5B)
        "hobbies" -> Color(0xFFE9BD4F)
        "operations" -> Color(0xFFC4BDB2)
        "personal" -> Color(0xFFEBA3BD)
        null, "" -> faint
        // Any other name gets one of these, always the same one.
        else -> Color(listOf(0xFFB091E8, 0xFF62C274, 0xFFDD8A5B, 0xFFE9BD4F, 0xFFEBA3BD, 0xFF7FA8F0)[((PixelFace.hash(id) shr 8) % 6u).toInt()])
    }

    fun status(s: TaskStatus) = when (s) {
        TaskStatus.TODO -> muted; TaskStatus.DOING -> accent; TaskStatus.BLOCKED -> red; TaskStatus.DONE -> green
    }
}

val builderColors = darkColorScheme(
    primary = C.text, onPrimary = C.bar, background = C.bg, onBackground = C.text, surface = C.card,
    onSurface = C.text, surfaceVariant = C.raised, onSurfaceVariant = C.muted, outline = C.lineStrong,
    surfaceContainer = C.card, surfaceContainerHigh = C.raised, surfaceContainerLow = C.bar, secondary = C.accent,
    error = C.red,
)

@Composable
fun BuilderTheme(content: @Composable () -> Unit) = MaterialTheme(colorScheme = builderColors, content = content)

private val cardShape = RoundedCornerShape(20.dp)

/** Glass: a little lighter towards the bottom, where the edge catches the light. */
private val edge = Brush.verticalGradient(listOf(Color(0x12FFFFFF), Color(0x17FFFFFF), Color(0x4DFFFFFF)))
private val sheen = Brush.verticalGradient(0.5f to Color.Transparent, 1f to Color(0x09FFFFFF))

fun Modifier.glass(shape: RoundedCornerShape, fill: Color = C.card) = clip(shape).background(fill).background(sheen).border(1.dp, edge, shape)

@Composable
fun Card(modifier: Modifier = Modifier, title: String? = null, subtitle: String? = null, content: @Composable ColumnScope.() -> Unit) {
    Column(
        modifier.fillMaxWidth().glass(cardShape).padding(18.dp)
    ) {
        if (title != null) {
            Row(Modifier.fillMaxWidth().padding(bottom = 10.dp), verticalAlignment = Alignment.Bottom) {
                Text(title, fontSize = 15.sp, fontWeight = FontWeight.Medium, color = C.text)
                Spacer(Modifier.weight(1f))
                if (subtitle != null) Text(subtitle, fontSize = 12.sp, color = C.faint)
            }
        }
        content()
    }
}

@Composable
fun Pill(text: String, color: Color = C.muted, filled: Boolean = false) {
    Text(
        text, fontSize = 11.sp, lineHeight = 14.sp, fontWeight = FontWeight.Medium, color = color, maxLines = 1, overflow = TextOverflow.Ellipsis,
        modifier = Modifier.clip(RoundedCornerShape(6.dp)).background(color.copy(alpha = if (filled) 0.16f else 0.09f))
            .padding(horizontal = 8.dp, vertical = 4.dp)
    )
}

@Composable
fun LiveBadge(state: String?) {
    when (state) {
        null -> Unit
        "working" -> Pill("Working", C.green, filled = true)
        "waiting" -> Pill("Waiting for you", C.amber, filled = true)
        else -> Pill("Standing by")
    }
}

@Composable
fun Dot(color: Color, size: Int = 8) = Box(Modifier.size(size.dp).clip(CircleShape).background(color))

@Composable
fun Avatar(name: String, color: Color, size: Int = 20) = Box(
    Modifier.size(size.dp).clip(RoundedCornerShape((size * 0.18).dp)).background(color.copy(alpha = 0.16f)), contentAlignment = Alignment.Center
) { Canvas(Modifier.size((size * 0.6).dp)) { face(name, Offset.Zero, this.size.width, color) } }

@Composable
fun PageTitle(title: String, subtitle: String? = null) = Column(Modifier.padding(bottom = 4.dp)) {
    Text(title, fontSize = 28.sp, fontWeight = FontWeight.Light, color = C.text)
    if (subtitle != null) Text(subtitle, fontSize = 13.sp, lineHeight = 18.sp, color = C.muted)
}

@Composable
fun Empty(text: String) = Text(text, fontSize = 13.sp, color = C.faint, modifier = Modifier.padding(vertical = 6.dp))

@Composable
fun ProgressBar(fraction: Float, color: Color) = Box(Modifier.fillMaxWidth().height(5.dp).clip(CircleShape).background(Color(0x0FFFFFFF))) {
    Box(Modifier.fillMaxWidth(fraction.coerceIn(0f, 1f)).height(5.dp).clip(CircleShape).background(color))
}

@Composable
fun StatTile(value: Int, label: String, modifier: Modifier = Modifier) = Column(
    modifier.glass(RoundedCornerShape(16.dp)).padding(14.dp),
    verticalArrangement = Arrangement.spacedBy(4.dp)
) {
    Text(label, fontSize = 12.sp, color = C.muted, maxLines = 1)
    Text("$value", fontSize = 28.sp, fontWeight = FontWeight.Light, color = C.text)
}
