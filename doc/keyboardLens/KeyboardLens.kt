// Kotlin translation of frontend/apps/kos/lens.lua (functions/keyboardLens.function), with the same bending
// as an AGSL shader. The numbers are checked against the Lua code by tools/keyboardLens/check.sh, and the
// shader is compiled and compared there too, on a computer. It has not run on an Android device.
//
// What a view under the keyboard shows is bent into the space the keyboard leaves. The view's program goes
// on drawing its full, unbent picture. Android 13 or newer (RuntimeShader):
//
//     val lens = KeyboardLens.gap(band, covered)                 // or KeyboardLens.hole(keyboard, outer)
//     val shader = RuntimeShader(KeyboardLens.SHADER)            // once
//     lens.uniforms().forEach { (name, v) -> shader.setFloatUniform(name, v) }
//     frame.setRenderEffect(RenderEffect.createRuntimeShaderEffect(shader, "content"))
//     // touches, before the view gets them:  lens.toSource(event.x, event.y)
//     // a pointer drawn over the view:       lens.toScreen(pointer.x, pointer.y)
//
// All coordinates are the view's own pixels. Set the uniforms and the effect again when the keyboard or the
// view changes, not on every frame: Android applies the effect whenever the view draws something new.
// It reaches the view and its children, not a SurfaceView inside it (a film, a camera).
package org.koreader.kos

import kotlin.math.abs
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.sqrt

data class Box(val x: Double, val y: Double, val w: Double, val h: Double) {
    val right get() = x + w
    val bottom get() = y + h
    fun has(px: Double, py: Double) = px >= x && px < right && py >= y && py < bottom
}

data class Spot(val x: Double, val y: Double)

interface KeyboardLens {
    /** Where a screen place comes from in the program's picture; null where the keyboard itself is. Outside the bent part: null too, nothing moved there. */
    fun toSource(x: Double, y: Double): Spot?
    /** Where a place of the program's picture is seen; null outside the bent part. */
    fun toScreen(x: Double, y: Double): Spot?
    /** Values for SHADER. */
    fun uniforms(): Map<String, FloatArray>

    companion object {
        const val STRIPS = 8 // how many strips the shader takes
        const val FULL = 0.995

        /**
         * The covered band goes into what `covered` (key blocks, a touchpad) leaves free of it. The band is cut
         * into strips in which the free pieces stay the same. Null: nothing is free, or the shape is too
         * complicated for the shader (more than STRIPS strips or 2 pieces beside each other).
         */
        fun gap(band: Box, covered: List<Box>): KeyboardLens? {
            val cuts = (covered.flatMap { listOf(it.y, it.bottom) } + band.y + band.bottom)
                .map { it.coerceIn(band.y, band.bottom) }.distinct().sorted()
            val strips = ArrayList<Strip>()
            var total = 0.0
            for ((y0, y1) in cuts.zipWithNext()) {
                var free = listOf(band.x to band.right)
                for (c in covered) if (c.w > 0 && c.y < y1 && c.bottom > y0) free = free.flatMap { (a, b) ->
                    listOf(a to min(b, c.x), max(a, c.right) to b).filter { it.second > it.first }
                }
                val length = free.sumOf { it.second - it.first }
                if (free.size > 2) return null
                strips.add(Strip(y0, y1, free, length, total))
                total += length * (y1 - y0)
            }
            return if (total <= 0 || strips.size > STRIPS) null else Gap(band, strips, total)
        }

        /** The part around a floating keyboard that takes part. */
        fun reach(shape: Box, screen: Box, reach: Double = 0.6): Box {
            val dx = floor(shape.w * reach); val dy = floor(shape.h * reach)
            val x = max(screen.x, shape.x - dx); val y = max(screen.y, shape.y - dy)
            return Box(x, y, min(screen.right, shape.right + dx) - x, min(screen.bottom, shape.bottom + dy) - y)
        }

        /** What lies behind `shape` goes into the ring between it and `outer`. Null when there is no ring. */
        fun hole(shape: Box, outer: Box): KeyboardLens? =
            if (shape.w <= 0 || shape.h <= 0 || (shape.w / outer.w >= FULL && shape.h / outer.h >= FULL)) null
            else Hole(shape, outer)

        /** AGSL. kind 0 = nothing bent, 1 = gap, 2 = hole. Four samples per pixel keep squeezed text readable. */
        const val SHADER = """
uniform shader content;
uniform float kind;
uniform float4 band;        // gap: the covered band x, y, w, h
uniform float2 gapSize;     // gap: number of strips, whole free area
uniform float4 strip[8];    // gap: top, bottom, free length, free area above
uniform float4 pieces[8];   // gap: x0, x1 of the first and of the second free piece
uniform float4 shape;       // hole: the keyboard x, y, w, h
uniform float4 outer;       // hole: the rectangle around it
uniform float2 pole;
uniform float2 share;       // hole: keyboard / outer on each axis

// xy = place in the program's picture; z = 1 seen, 0 covered by the keyboard; w = 1 inside the bent part
float4 toSource(float2 p) {
    if (kind > 0.5 && kind < 1.5) {
        if (p.y < band.y || p.y >= band.y + band.w || p.x < band.x || p.x >= band.x + band.z) return float4(p, 1.0, 0.0);
        for (int i = 0; i < 8; i++) {
            if (float(i) < gapSize.x && p.y >= strip[i].x && p.y < strip[i].y) {
                float first = pieces[i].y - pieces[i].x;
                float left = -1.0;
                if (p.x >= pieces[i].x && p.x < pieces[i].y) left = p.x - pieces[i].x;
                if (p.x >= pieces[i].z && p.x < pieces[i].w) left = first + p.x - pieces[i].z;
                if (left < 0.0) return float4(p, 0.0, 1.0);
                float v = (strip[i].w + (p.y - strip[i].x) * strip[i].z) / gapSize.y;
                return float4(band.x + band.z * left / strip[i].z, band.y + band.w * v, 1.0, 1.0);
            }
        }
        return float4(p, 0.0, 1.0);
    }
    if (kind > 1.5) {
        float2 end = outer.xy + outer.zw;
        if (p.x < outer.x || p.y < outer.y || p.x >= end.x || p.y >= end.y) return float4(p, 1.0, 0.0);
        if (p.x >= shape.x && p.y >= shape.y && p.x < shape.x + shape.z && p.y < shape.y + shape.w) return float4(p, 0.0, 1.0);
        float2 d = p - pole;
        float2 room = float2(d.x < 0.0 ? pole.x - outer.x : end.x - pole.x, d.y < 0.0 ? pole.y - outer.y : end.y - pole.y);
        float2 bend = float2(share.x < 0.995 ? 1.0 : 0.0, share.y < 0.995 ? 1.0 : 0.0);
        float2 X = bend * abs(d) / max(room, float2(0.001));
        float rho = max(X.x, X.y);
        if (rho < 0.000001) return float4(p, 1.0, 1.0);
        float a = rho / max(X.x / share.x, X.y / share.y);
        float k = a * a / ((1.0 - a) * (1.0 - a));
        float f = max(0.0, 1.0 - k * (1.0 - rho) * (1.0 - rho) / (rho * rho));
        return float4(pole + mix(d, d * f, bend), 1.0, 1.0);
    }
    return float4(p, 1.0, 0.0);
}

half4 main(float2 p) {
    float4 q = toSource(p);
    if (q.w < 0.5) return content.eval(p);
    if (q.z < 0.5) return half4(0.0, 0.0, 0.0, 1.0);  // behind the keyboard: nobody sees it
    half4 sum = half4(0.0);
    float n = 0.0;
    float4 a = toSource(p + float2(-0.375, -0.125));
    float4 b = toSource(p + float2(0.125, -0.375));
    float4 c = toSource(p + float2(0.375, 0.125));
    float4 d = toSource(p + float2(-0.125, 0.375));
    if (a.z > 0.5) { sum += content.eval(a.xy); n += 1.0; }
    if (b.z > 0.5) { sum += content.eval(b.xy); n += 1.0; }
    if (c.z > 0.5) { sum += content.eval(c.xy); n += 1.0; }
    if (d.z > 0.5) { sum += content.eval(d.xy); n += 1.0; }
    return n > 0.0 ? sum / half(n) : content.eval(q.xy);
}
"""
    }
}

private class Strip(val y0: Double, val y1: Double, val free: List<Pair<Double, Double>>, val length: Double, val above: Double)

private class Gap(val band: Box, val strips: List<Strip>, val total: Double) : KeyboardLens {
    override fun toSource(x: Double, y: Double): Spot? {
        val s = strips.firstOrNull { y >= it.y0 && y < it.y1 } ?: return null
        var left = 0.0
        for ((a, b) in s.free) {
            if (x >= a && x < b) return Spot(
                band.x + band.w * (left + x - a) / s.length,
                band.y + band.h * (s.above + (y - s.y0) * s.length) / total,
            )
            left += b - a
        }
        return null
    }

    override fun toScreen(x: Double, y: Double): Spot? {
        if (!band.has(x, y)) return null
        val want = (y - band.y) / band.h * total
        val s = strips.last { it.length > 0 && it.above <= want }
        val down = min(s.y0 + (want - s.above) / s.length, s.y1 - 1e-9)
        var left = (x - band.x) / band.w * s.length
        for ((a, b) in s.free) {
            if (left < b - a) return Spot(a + left, down)
            left -= b - a
        }
        return Spot(s.free.last().second - 1e-9, down)
    }

    override fun uniforms(): Map<String, FloatArray> {
        val at = FloatArray(4 * KeyboardLens.STRIPS); val pieces = FloatArray(4 * KeyboardLens.STRIPS)
        strips.forEachIndexed { i, s ->
            listOf(s.y0, s.y1, s.length, s.above).forEachIndexed { j, v -> at[4 * i + j] = v.toFloat() }
            s.free.forEachIndexed { j, (a, b) -> pieces[4 * i + 2 * j] = a.toFloat(); pieces[4 * i + 2 * j + 1] = b.toFloat() }
        }
        return none + mapOf("kind" to floatArrayOf(1f), "band" to band.floats(),
            "gapSize" to floatArrayOf(strips.size.toFloat(), total.toFloat()), "strip" to at, "pieces" to pieces)
    }
}

private class Hole(val shape: Box, val outer: Box) : KeyboardLens {
    val ax = shape.w / outer.w
    val ay = shape.h / outer.h
    val bendX = ax < KeyboardLens.FULL
    val bendY = ay < KeyboardLens.FULL
    val cx = pole(shape.x, shape.w, outer.x, outer.w)
    val cy = pole(shape.y, shape.h, outer.y, outer.h)

    private fun pole(k: Double, size: Double, o: Double, all: Double): Double {
        val l = k - o; val r = o + all - k - size
        return if (l + r <= 0) k + size / 2 else k + size * l / (l + r)
    }

    /** Distance from the pole (1 = edge of outer) and k of the ray. */
    private fun ray(x: Double, y: Double): Pair<Double, Double> {
        val dx = x - cx; val dy = y - cy
        val roomX = if (dx < 0) cx - outer.x else outer.right - cx
        val roomY = if (dy < 0) cy - outer.y else outer.bottom - cy
        val sx = if (bendX && roomX > 0) abs(dx) / roomX else 0.0
        val sy = if (bendY && roomY > 0) abs(dy) / roomY else 0.0
        val rho = max(sx, sy)
        if (rho < 1e-9) return 0.0 to 0.0
        val a = rho / max(sx / ax, sy / ay)
        return rho to a * a / ((1 - a) * (1 - a))
    }

    private fun along(x: Double, y: Double, f: Double) =
        Spot(if (bendX) cx + (x - cx) * f else x, if (bendY) cy + (y - cy) * f else y)

    override fun toSource(x: Double, y: Double): Spot? {
        if (!outer.has(x, y) || shape.has(x, y)) return null
        val (rho, k) = ray(x, y)
        return along(x, y, if (rho == 0.0) 0.0 else max(0.0, 1 - k * (1 - rho) * (1 - rho) / (rho * rho)))
    }

    override fun toScreen(x: Double, y: Double): Spot? {
        if (!outer.has(x, y)) return null
        val (s, k) = ray(x, y)
        if (s == 0.0) return nearestEdge(x, y)
        return along(x, y, 2 * k / (2 * k - s + sqrt(s * s + 4 * k * (1 - s))) / s)
    }

    /** The pole itself has no direction. */
    private fun nearestEdge(x: Double, y: Double): Spot {
        val out = ArrayList<Spot>()
        if (bendY && shape.y > outer.y) out.add(Spot(x, shape.y - 1e-6))
        if (bendY && outer.bottom > shape.bottom) out.add(Spot(x, shape.bottom))
        if (bendX && shape.x > outer.x) out.add(Spot(shape.x - 1e-6, y))
        if (bendX && outer.right > shape.right) out.add(Spot(shape.right, y))
        return out.minBy { abs(it.x - x) + abs(it.y - y) }
    }

    override fun uniforms() = none + mapOf("kind" to floatArrayOf(2f), "shape" to shape.floats(), "outer" to outer.floats(),
        "pole" to floatArrayOf(cx.toFloat(), cy.toFloat()), "share" to floatArrayOf(ax.toFloat(), ay.toFloat()))
}

private fun Box.floats() = floatArrayOf(x.toFloat(), y.toFloat(), w.toFloat(), h.toFloat())

private val none = mapOf("kind" to FloatArray(1), "band" to FloatArray(4), "gapSize" to FloatArray(2),
    "strip" to FloatArray(4 * KeyboardLens.STRIPS), "pieces" to FloatArray(4 * KeyboardLens.STRIPS),
    "shape" to FloatArray(4), "outer" to FloatArray(4), "pole" to FloatArray(2), "share" to FloatArray(2))
