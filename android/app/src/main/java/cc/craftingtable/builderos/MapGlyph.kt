package cc.craftingtable.builderos

import androidx.compose.ui.geometry.CornerRadius
import androidx.compose.ui.geometry.Offset
import androidx.compose.ui.geometry.Rect
import androidx.compose.ui.geometry.Size
import androidx.compose.ui.graphics.Color
import androidx.compose.ui.graphics.Path
import androidx.compose.ui.graphics.PathEffect
import androidx.compose.ui.graphics.StrokeCap
import androidx.compose.ui.graphics.drawscope.DrawScope
import androidx.compose.ui.graphics.drawscope.Stroke
import kotlin.math.floor
import kotlin.math.sqrt

/**
 * The shapes on the map, the same as the Mac app's MapGlyph.swift. Size, depth and detail all say how much
 * something matters: ore block, framed face, cut gem, chest, small square.
 */
fun DrawScope.glyph(n: MapNode, p: Offset, r: Float, alpha: Float) {
    val color = C.department(n.department)
    when (n.kind) {
        NodeKind.CORE -> Unit   // drawn by core(), which needs the live report
        NodeKind.DEPARTMENT -> ore(n.label, color, p, r, alpha)
        NodeKind.AGENT -> tile(n.label, color, p, r, alpha)
        NodeKind.GOAL -> gem(color, n.progress, p, r, alpha)
        NodeKind.PROJECT -> chest(color, p, r, alpha)
        NodeKind.TASK -> task(color, n.status ?: TaskStatus.TODO, p, r, alpha)
    }
}

fun healthColor(level: String?) = when (level) { "ok" -> C.accent; "attention" -> C.amber; "problem" -> C.red; else -> C.faint }

/**
 * The coordinator: a small planet built of blocks, with its face in the colour of the last round.
 * Each segment of the ring is one agent: green working, grey standing by, amber missing.
 */
fun DrawScope.core(name: String, level: String?, agents: List<String?>, p: Offset, r: Float, alpha: Float) {
    val ball = r * 0.82f
    val n = 19
    val cell = ball * 2 / n
    drawCircle(C.bg, r, p)
    for (y in 0 until n) for (x in 0 until n) {
        val u = (x + 0.5f) / n * 2 - 1
        val v = (y + 0.5f) / n * 2 - 1
        val d = u * u + v * v
        if (d > 1) continue
        // Light from the top left, in steps, so it reads as blocks and not as a glossy ball.
        val light = (-0.5f * u - 0.6f * v + 0.62f * sqrt(1 - d)).coerceAtLeast(0f)
        val speck = (PixelFace.hash("core$x.$y") % 3u).toInt() * 0.035f
        val shade = 0.19f + floor(light * 5) / 5 * 0.6f + speck
        drawRect(Color((shade * 0.93f).coerceAtMost(1f), (shade * 0.98f).coerceAtMost(1f), (shade * 1.1f).coerceAtMost(1f), alpha),
            Offset(p.x - ball + x * cell, p.y - ball + y * cell), Size(cell + 0.5f, cell + 0.5f))
    }
    val side = cell * 9   // the visor sits on the block grid, in the middle
    drawRect(C.bar.copy(alpha = alpha), p - Offset(side / 2, side / 2), Size(side, side))
    face(name, p - Offset(side / 2 - cell, side / 2 - cell), side - cell * 2, healthColor(level).copy(alpha = alpha))

    if (agents.isEmpty()) return
    val ring = r * 0.95f
    val gap = if (agents.size == 1) 0f else 12f
    val step = 360f / agents.size
    agents.forEachIndexed { i, state ->
        val color = when (state) { "working" -> C.green; null, "waiting" -> C.amber; else -> C.muted.copy(alpha = 0.75f) }
        drawArc(color.copy(alpha = color.alpha * alpha), -90 + i * step + gap / 2, step - gap, false, p - Offset(ring, ring), Size(ring * 2, ring * 2),
            style = Stroke((r * 0.065f).coerceAtLeast(1.5f * density), pathEffect = if (state == null) PathEffect.dashPathEffect(floatArrayOf(r * 0.08f, r * 0.08f)) else null))
    }
}

private fun polygon(points: List<Offset>) = Path().apply {
    moveTo(points[0].x, points[0].y)
    for (q in points.drop(1)) lineTo(q.x, q.y)
    close()
}

private class Face(val origin: Offset, val u: Offset, val v: Offset, val shade: Color) {
    fun on(a: Float, b: Float) = origin + u * a + v * b
}

/** A cube seen from above one corner: bright top, plain left, shaded right, flecked like ore. */
private fun DrawScope.ore(name: String, color: Color, p: Offset, r: Float, alpha: Float) {
    val w = r * 0.866f
    val h = r * 0.5f
    fun at(x: Float, y: Float) = p + Offset(x, y)
    val white = { a: Float -> Color.White.copy(alpha = a * alpha) }
    val black = { a: Float -> Color.Black.copy(alpha = a * alpha) }
    drawPath(polygon(listOf(at(0f, -r), at(w, -h), at(w, h), at(0f, r), at(-w, h), at(-w, -h))), color.copy(alpha = alpha))
    listOf(
        Face(at(0f, -r), Offset(w, h), Offset(-w, h), white(0.26f)),
        Face(at(-w, -h), Offset(w, h), Offset(0f, r), black(0.10f)),
        Face(p, Offset(w, -h), Offset(0f, r), black(0.36f)),
    ).forEachIndexed { k, f ->
        drawPath(polygon(listOf(f.on(0f, 0f), f.on(1f, 0f), f.on(1f, 1f), f.on(0f, 1f))), f.shade)
        for (cell in 0 until 16) {
            val roll = (PixelFace.hash("$name$k$cell") % 9u).toInt()
            if (roll >= 4) continue
            val a = cell % 4 / 4f
            val b = cell / 4 / 4f
            drawPath(polygon(listOf(f.on(a, b), f.on(a + 0.25f, b), f.on(a + 0.25f, b + 0.25f), f.on(a, b + 0.25f))), if (roll < 2) white(0.16f) else black(0.13f))
        }
    }
    val edge = (r * 0.035f).coerceAtLeast(density * 0.8f)   // the near edges catch the light
    for (end in listOf(at(-w, -h), at(w, -h), at(0f, r))) drawLine(white(0.30f), p, end, edge)
}

private fun DrawScope.tile(name: String, color: Color, p: Offset, r: Float, alpha: Float) {
    val at = p - Offset(r, r)
    val size = Size(r * 2, r * 2)
    val corner = CornerRadius(r * 0.34f)
    drawRoundRect(C.raised.copy(alpha = alpha), at, size, corner)
    drawRoundRect(color.copy(alpha = 0.14f * alpha), at, size, corner)
    drawRoundRect(color.copy(alpha = 0.85f * alpha), at, size, corner, style = Stroke((r * 0.09f).coerceAtLeast(density)))
    face(name, p - Offset(r * 0.58f, r * 0.58f), r * 1.16f, color.copy(alpha = alpha))
}

/** A cut stone inside a ring that fills as its tasks get finished. */
private fun DrawScope.gem(color: Color, progress: Float, p: Offset, r: Float, alpha: Float) {
    val line = (r * 0.15f).coerceAtLeast(1.2f * density)
    val ring = r - line / 2
    drawCircle(C.bg, r, p)
    drawCircle(color.copy(alpha = 0.28f * alpha), ring, p, style = Stroke(line))
    if (progress > 0f) drawArc(color.copy(alpha = alpha), -90f, 360f * progress.coerceAtMost(1f), false,
        p - Offset(ring, ring), Size(ring * 2, ring * 2), style = Stroke(line, cap = StrokeCap.Round))
    val s = r * 0.62f
    fun at(x: Float, y: Float) = p + Offset(x * s, y * s)
    val l = at(-1f, -0.25f)
    val tl = at(-0.55f, -0.8f)
    val tr = at(0.55f, -0.8f)
    val rt = at(1f, -0.25f)
    val b = at(0f, 0.95f)
    val ml = at(-0.4f, -0.25f)
    val mr = at(0.4f, -0.25f)
    drawPath(polygon(listOf(l, tl, tr, rt, b)), color.copy(alpha = alpha))
    drawPath(polygon(listOf(tl, tr, mr, ml)), Color.White.copy(alpha = 0.45f * alpha))
    drawPath(polygon(listOf(l, tl, ml)), Color.White.copy(alpha = 0.18f * alpha))
    drawPath(polygon(listOf(ml, mr, b)), Color.White.copy(alpha = 0.14f * alpha))
    drawPath(polygon(listOf(mr, rt, b)), Color.Black.copy(alpha = 0.28f * alpha))
}

private fun DrawScope.chest(color: Color, p: Offset, r: Float, alpha: Float) {
    val at = Offset(p.x - r, p.y - r * 0.82f)
    val size = Size(r * 2, r * 1.64f)
    val corner = CornerRadius(r * 0.2f)
    drawRoundRect(C.bg, at, size, corner)
    drawRoundRect(color.copy(alpha = 0.42f * alpha), at, size, corner)
    drawRoundRect(color.copy(alpha = 0.62f * alpha), at, Size(size.width, size.height * 0.4f), corner)
    drawRect(C.bg.copy(alpha = 0.8f * alpha), Offset(at.x, at.y + size.height * 0.4f), Size(size.width, (r * 0.14f).coerceAtLeast(density)))
    drawRoundRect(C.text.copy(alpha = alpha), Offset(p.x - r * 0.2f, at.y + size.height * 0.3f), Size(r * 0.4f, r * 0.52f), CornerRadius(r * 0.08f))
}

/** Hollow while it waits, solid while it moves, faint once it's done. */
private fun DrawScope.task(color: Color, status: TaskStatus, p: Offset, r: Float, alpha: Float) {
    fun square(k: Float, c: Color) = drawRoundRect(c.copy(alpha = c.alpha * alpha), p - Offset(k, k), Size(k * 2, k * 2), CornerRadius(k * 0.3f))
    when (status) {
        TaskStatus.TODO -> {
            val line = (r * 0.28f).coerceAtLeast(density)
            val k = r - line / 2
            drawRoundRect(C.bg, p - Offset(r, r), Size(r * 2, r * 2), CornerRadius(r * 0.3f))
            drawRoundRect(color.copy(alpha = 0.75f * alpha), p - Offset(k, k), Size(k * 2, k * 2), CornerRadius(k * 0.3f), style = Stroke(line))
        }
        TaskStatus.DOING -> { square(r * 1.3f, C.text); square(r * 0.85f, color) }
        TaskStatus.BLOCKED -> {
            square(r * 1.3f, C.red)
            drawRect(C.bg.copy(alpha = alpha), Offset(p.x - r * 0.75f, p.y - r * 0.22f), Size(r * 1.5f, r * 0.44f))
        }
        TaskStatus.DONE -> {
            square(r, C.link)
            val tick = Path().apply { moveTo(p.x - r * 0.5f, p.y); lineTo(p.x - r * 0.1f, p.y + r * 0.42f); lineTo(p.x + r * 0.55f, p.y - r * 0.42f) }
            drawPath(tick, C.text.copy(alpha = 0.8f * alpha), style = Stroke((r * 0.24f).coerceAtLeast(density * 0.9f)))
        }
    }
}

/** Finds room for names. Ask in order of importance: whoever comes first gets the space. */
class LabelPlacer(blocks: List<Rect>) {
    private val taken = blocks.toMutableList()

    /** Below the block if it's free, then above, right and left; null when there is no room, unless it has to be shown. */
    fun place(size: Size, p: Offset, r: Float, gap: Float, always: Boolean = false): Rect? {
        val spots = listOf(
            Offset(p.x - size.width / 2, p.y + r + gap), Offset(p.x - size.width / 2, p.y - r - gap - size.height),
            Offset(p.x + r + gap, p.y - size.height / 2), Offset(p.x - r - gap - size.width, p.y - size.height / 2),
        ).map { Rect(it, size) }
        val spot = spots.firstOrNull { s -> taken.none { it.overlaps(s) } } ?: if (always) spots[0] else return null
        taken += spot
        return spot
    }
}
