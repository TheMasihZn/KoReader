// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

import android.content.Context
import android.graphics.Canvas
import android.graphics.Color
import android.graphics.Paint
import android.graphics.Path
import android.view.GestureDetector
import android.view.MotionEvent
import android.view.ScaleGestureDetector
import android.view.View
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import kotlin.math.hypot
import kotlin.math.max

/**
 * The input → output visualizer layer. Black-and-white blueprint style.
 * x = time, one lane per device · app. Lines join each chain, so a tapped
 * notification visibly jumps from its app's lane to the lane of the app it opened.
 * Shapes: ● posted  ○ updated  ◌ seen (accessibility)  ◆ toast
 *         ■ removed by tap  □ removed otherwise  ▲ app opened
 * Drag to move, pinch to zoom time, tap a mark for its details.
 */
class TimelineView(c: Context) : View(c) {
    var onChainTap: ((Chain) -> Unit)? = null
    var chains: List<Chain> = emptyList()
        set(v) { field = v; rebuild(); invalidate() }

    private val d = resources.displayMetrics.density
    private val laneH = 56 * d
    private val axisH = 28 * d
    private val pad = 16 * d

    private var lanes = listOf<String>()
    private var t0 = 0L
    private var pxPerMs = 0f
    private var offsetX = 0f
    private var offsetY = 0f

    private val ink = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK; strokeWidth = 2 * d }
    private val hollow = Paint(ink).apply { style = Paint.Style.STROKE }
    private val faint = Paint().apply { color = Color.rgb(225, 225, 225); strokeWidth = 1 * d }
    private val stripe = Paint().apply { color = Color.rgb(246, 246, 246) }
    private val label = Paint(Paint.ANTI_ALIAS_FLAG).apply { color = Color.BLACK; textSize = 12 * d }
    private val small = Paint(label).apply { textSize = 10 * d; color = Color.DKGRAY }

    private val hits = ArrayList<Triple<Float, Float, Chain>>()

    private fun rebuild() {
        val events = chains.flatMap { it.events }
        lanes = events.map { it.lane }.distinct().sorted()
        if (events.isEmpty()) return
        t0 = events.minOf { it.time }
        if (pxPerMs == 0f && width > 0) fitLastHour(events.maxOf { it.time })
    }

    private fun fitLastHour(tEnd: Long) {
        val span = max(60_000L, minOf(3_600_000L, tEnd - t0))
        pxPerMs = (width - 2 * pad) / span.toFloat()
        offsetX = (tEnd - t0) * pxPerMs - (width - 2 * pad)
    }

    override fun onSizeChanged(w: Int, h: Int, ow: Int, oh: Int) { pxPerMs = 0f; rebuild() }

    private fun xOf(t: Long) = pad + (t - t0) * pxPerMs - offsetX
    private fun yOf(lane: String) = axisH + lanes.indexOf(lane) * laneH + laneH / 2 - offsetY

    override fun onDraw(canvas: Canvas) {
        canvas.drawColor(Color.WHITE)
        hits.clear()
        if (lanes.isEmpty()) {
            canvas.drawText("No notifications yet. Waiting…", pad, axisH + pad, label)
            return
        }
        // lanes
        lanes.forEachIndexed { i, name ->
            val top = axisH + i * laneH - offsetY
            if (i % 2 == 0) canvas.drawRect(0f, top, width.toFloat(), top + laneH, stripe)
            canvas.drawText(name, pad / 2, top + 14 * d, small)
        }
        drawAxis(canvas)
        // chains
        for (c in chains) {
            var px = Float.NaN; var py = Float.NaN
            for (e in c.events) {
                val x = xOf(e.time); val y = yOf(e.lane)
                if (!px.isNaN()) canvas.drawLine(px, py, x, y, ink)
                px = x; py = y
            }
            for (e in c.events) {
                val x = xOf(e.time); val y = yOf(e.lane)
                if (x < -20 || x > width + 20) continue
                mark(canvas, e, x, y)
                hits += Triple(x, y, c)
            }
        }
    }

    private fun drawAxis(canvas: Canvas) {
        val steps = longArrayOf(1_000, 5_000, 15_000, 60_000, 300_000, 900_000, 3_600_000, 10_800_000, 21_600_000, 86_400_000)
        val step = steps.firstOrNull { it * pxPerMs >= 110 * d } ?: steps.last()
        val fmt = SimpleDateFormat(if (step < 60_000) "HH:mm:ss" else if (step < 86_400_000) "HH:mm" else "dd MMM", Locale.getDefault())
        val leftT = t0 + ((offsetX - pad) / pxPerMs).toLong()
        var t = leftT - leftT % step
        while (xOf(t) < width) {
            val x = xOf(t)
            canvas.drawLine(x, axisH, x, height.toFloat(), faint)
            canvas.drawText(fmt.format(Date(t)), x + 3 * d, axisH - 8 * d, label)
            t += step
        }
        canvas.drawLine(0f, axisH, width.toFloat(), axisH, ink)
    }

    private fun mark(canvas: Canvas, e: EventRecord, x: Float, y: Float) {
        val r = 6 * d
        when (e.kind) {
            Kind.POSTED -> canvas.drawCircle(x, y, r, ink)
            Kind.UPDATED -> canvas.drawCircle(x, y, r, hollow)
            Kind.SEEN -> canvas.drawCircle(x, y, r / 2, hollow)
            Kind.TOAST -> canvas.drawPath(Path().apply {
                moveTo(x, y - r); lineTo(x + r, y); lineTo(x, y + r); lineTo(x - r, y); close()
            }, ink)
            Kind.REMOVED -> canvas.drawRect(x - r, y - r, x + r, y + r, if (e.reason == "click") ink else hollow)
            Kind.APP_OPENED -> canvas.drawPath(Path().apply {
                moveTo(x, y - r); lineTo(x + r, y + r); lineTo(x - r, y + r); close()
            }, ink)
            else -> canvas.drawCircle(x, y, r, hollow)
        }
    }

    private val scaler = ScaleGestureDetector(c, object : ScaleGestureDetector.SimpleOnScaleGestureListener() {
        override fun onScale(s: ScaleGestureDetector): Boolean {
            val focusMs = (s.focusX - pad + offsetX) / pxPerMs
            pxPerMs = (pxPerMs * s.scaleFactor).coerceIn(1e-7f, 1f)
            offsetX = focusMs * pxPerMs - s.focusX + pad
            invalidate(); return true
        }
    })

    private val gestures = GestureDetector(c, object : GestureDetector.SimpleOnGestureListener() {
        override fun onDown(e: MotionEvent) = true
        override fun onScroll(e1: MotionEvent?, e2: MotionEvent, dx: Float, dy: Float): Boolean {
            offsetX += dx
            offsetY = (offsetY + dy).coerceIn(0f, max(0f, axisH + lanes.size * laneH - height))
            invalidate(); return true
        }
        override fun onSingleTapUp(e: MotionEvent): Boolean {
            val hit = hits.minByOrNull { hypot(it.first - e.x, it.second - e.y) } ?: return false
            if (hypot(hit.first - e.x, hit.second - e.y) < 28 * d) onChainTap?.invoke(hit.third)
            return true
        }
    })

    override fun onTouchEvent(e: MotionEvent): Boolean {
        scaler.onTouchEvent(e)
        if (!scaler.isInProgress) gestures.onTouchEvent(e)
        return true
    }
}
