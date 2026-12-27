// Kotlin translation of frontend/apps/kos/lens.lua (functions/keyboardLens.function), with the same bending
// as an AGSL shader. The numbers are checked against the Lua code by tools/keyboardLens/check.sh, and the
// shader is compiled and compared there too, on a computer. It has not run on an Android device.
//
// What a view under the keyboard shows is bent into the space the keyboard leaves. The view's program goes
// on drawing its full, unbent picture. Android 13 or newer (RuntimeShader):
//
//     val lens = KeyboardLens.bridge(band, mouth, room)          // the gap of a split keyboard; null: too little room, then
//         ?: KeyboardLens.gap(band, covered)                     // a free space of any shape, with a jump at its edge
//     // or, floating:  KeyboardLens.hole(keyboard, KeyboardLens.reach(keyboard, screen))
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

import kotlin.math.PI
import kotlin.math.abs
import kotlin.math.acos
import kotlin.math.cos
import kotlin.math.exp
import kotlin.math.floor
import kotlin.math.max
import kotlin.math.min
import kotlin.math.pow
import kotlin.math.sin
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

        /**
         * The covered band goes into the gap `mouth`, whose top lies on the band's top, without a break for a pointer that
         * crosses. room: how many pixels above the band may take part. Null: less than 24, use gap then.
         */
        fun bridge(band: Box, mouth: Box, room: Double): KeyboardLens? {
            val side = max(mouth.x - band.x, band.right - mouth.right)
            val r = min(room, floor(0.7 * side))
            return if (r < 24 || mouth.w < 1 || mouth.h < 1 || side < 1) null else Bridge(band, mouth, r)
        }

        /** The share of its speed that a pointer at (x, y) of the program's picture keeps: never seen much faster than normal. */
        fun pace(lens: KeyboardLens, x: Double, y: Double, dx: Double, dy: Double): Double {
            val way = sqrt(dx * dx + dy * dy)
            if (way == 0.0) return 1.0
            val a = lens.toScreen(x - dx / way / 2, y - dy / way / 2) ?: return 1.0
            val b = lens.toScreen(x + dx / way / 2, y + dy / way / 2) ?: return 1.0
            val t = sqrt((b.x - a.x).pow(2) + (b.y - a.y).pow(2)) - 1
            return if (t <= 0) 1.0 else if (t >= 1) 1 / (1 + t) else 1 - 1.25 * t * t + 0.75 * t * t * t
        }

        /** One step of a critically damped spring: place and speed. For a pointer whose place changes sides. */
        fun glide(p: Double, v: Double, to: Double, dt: Double, w: Double = 18.0): Spot {
            val d = p - to; val b = v + w * d; val fade = exp(-w * dt)
            return Spot(to + (d + b * dt) * fade, (v - w * b * dt) * fade)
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

        /** AGSL. kind 0 = nothing bent, 1 = gap, 2 = hole, 3 = bridge. Four samples per pixel keep squeezed text readable. */
        const val SHADER = """
uniform shader content;
uniform float kind;
uniform float4 band;        // gap: the covered band x, y, w, h
uniform float2 gapSize;     // gap: number of strips, whole free area
uniform float4 strip[8];    // gap: top, bottom, free length, free area above
uniform float4 pieces[8];   // gap: x0, x1 of the first and of the second free piece
uniform float4 shape;       // hole: the keyboard x, y, w, h
uniform float4 outer;       // hole: the rectangle around it
uniform float4 mouth;       // bridge: the gap x, y, w, h
uniform float4 level;       // bridge: y0, y1, y2, half width of the rounding
uniform float4 near;        // bridge: the stretching at the edge of the screen
uniform float squeeze;      // bridge: q
uniform float middle;       // bridge: where the middle of the lens is, share of the width
uniform float2 pole;
uniform float2 share;       // hole: keyboard / outer on each axis

float ramp(float p) { return 0.5 - 0.5 * cos(3.14159265 * clamp(p, 0.0, 1.0)); }

// bridge: how far column x is stretched down to the keyboard
float stretch(float x) {
    float size = 0.0;
    float from = 0.0;
    if (x < mouth.x) { size = mouth.x - band.x; from = x - band.x; }
    if (x > mouth.x + mouth.z) { size = band.x + band.z - mouth.x - mouth.z; from = band.x + band.z - x; }
    if (size <= 0.0) return 0.0;
    float p = max(0.0, from / size);
    if (p < 0.15) { float z = 0.15 - p; return near.x - near.y * z + near.z * z * z + near.w * z * z * z; }
    float d = band.y - level.y - (level.z - level.y) * acos(max(-1.0, 1.0 - 2.0 * p)) / 3.14159265;
    if (d >= level.w) return d;
    if (d <= -level.w) return 0.0;
    return (d + level.w) * (d + level.w) / (4.0 * level.w);
}

// bridge: the height t before the stretching, p + g c(p) = want, like Kepler's equation
float unstretch(float2 at) {
    float e = stretch(at.x);
    if (e <= 0.0 || at.y <= level.x) return at.y;
    if (at.y >= level.y + e) return at.y - e;
    float H = level.y - level.x;
    float g = e / H;
    float want = (at.y - level.x) / H;
    float lo = 0.0;
    float hi = 1.0;
    float p = min(1.0, want / (1.0 + g));
    for (int i = 0; i < 7; i++) {
        float miss = p + g * ramp(p) - want;
        if (miss > 0.0) { hi = p; } else { lo = p; }
        p -= miss / (1.0 + g * 1.57079633 * sin(3.14159265 * p));
        if (p < lo || p > hi) p = 0.5 * (lo + hi);
    }
    return level.x + p * H;
}

// bridge: the lens of two equal masses, one behind each half (K = 1.8); p from the middle of the free width, W / z wide
float across(float p, float z) {
    float q = min(abs(p), 1.0);
    return sign(p) * (q / z + (1.0 - 1.0 / z) * q * 0.8 / (1.8 - q * q));
}

float norm12(float2 v) {  // a rectangle with round corners: no crease along its diagonals
    float big = max(v.x, v.y);
    return big <= 0.0 ? 0.0 : big * pow(1.0 + pow(min(v.x, v.y) / big, 12.0), 1.0 / 12.0);
}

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
    if (kind > 2.5) {
        if (p.y < level.x || p.y >= mouth.y + mouth.w || p.x < band.x || p.x >= band.x + band.z) return float4(p, 1.0, 0.0);
        if (p.y >= band.y && (p.x < mouth.x || p.x >= mouth.x + mouth.z)) return float4(p, 0.0, 1.0);
        float t = unstretch(p);
        float xi = ramp((t - level.y) / (level.z - level.y));
        float l = band.x + (mouth.x - band.x) * xi;
        float r = band.x + band.z + (mouth.x + mouth.z - band.x - band.z) * xi;
        float s = t - level.x;
        float d = (p.x - l) / (r - l) - middle;
        float side = d < 0.0 ? middle : 1.0 - middle;
        float v = side > 0.0 ? side * across(d / side, band.z / (r - l)) : 0.0;
        return float4(band.x + band.z * (middle + v), level.x + s / (1.0 - squeeze * s), 1.0, 1.0);
    }
    if (kind > 1.5) {
        float2 end = outer.xy + outer.zw;
        if (p.x < outer.x || p.y < outer.y || p.x >= end.x || p.y >= end.y) return float4(p, 1.0, 0.0);
        if (p.x >= shape.x && p.y >= shape.y && p.x < shape.x + shape.z && p.y < shape.y + shape.w) return float4(p, 0.0, 1.0);
        float2 d = p - pole;
        float2 room = float2(d.x < 0.0 ? pole.x - outer.x : end.x - pole.x, d.y < 0.0 ? pole.y - outer.y : end.y - pole.y);
        float2 bend = float2(share.x < 0.995 ? 1.0 : 0.0, share.y < 0.995 ? 1.0 : 0.0);
        float2 X = bend * abs(d) / max(room, float2(0.001));
        float rho = norm12(X);
        if (rho >= 1.0) return float4(p, 1.0, 0.0);
        if (rho < 0.000001) return float4(p, 1.0, 1.0);
        float a = rho / norm12(X / share);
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

private class Bridge(val band: Box, val mouth: Box, room: Double) : KeyboardLens {
    val y0 = band.y - room
    val y1 = band.y - room / 2
    val y2 = band.y + min(0.06 * room, mouth.h / 4)
    val hinge = (y2 - band.y) / 2
    val all = band.bottom - y0
    val seen = mouth.bottom - y0
    val q = 1 / seen - 1 / all
    val m = (mouth.x - band.x) / (band.w - mouth.w) // the middle of the lens
    val rise = y1 - y0
    val fall = y2 - y1
    val near: DoubleArray // value, slope, half the curvature at NEAR, and the cube that ends at the keyboard

    init {
        val w = NEAR * (1 - NEAR)
        val e = band.y - y1
        val d0 = e - fall * acos(1 - 2 * NEAR) / PI
        val d1 = -fall / (PI * sqrt(w))
        val d2 = fall * (1 - 2 * NEAR) / (4 * PI * w * sqrt(w))
        near = doubleArrayOf(d0, d1, d2, (e - d0 + d1 * NEAR - d2 * NEAR * NEAR) / (NEAR * NEAR * NEAR))
    }

    private fun ramp(p: Double) = (1 - cos(PI * p.coerceIn(0.0, 1.0))) / 2

    private fun sides(t: Double): Pair<Double, Double> {
        val xi = ramp((t - y1) / fall)
        return band.x + (mouth.x - band.x) * xi to band.right + (mouth.right - band.right) * xi
    }

    private fun stretch(x: Double): Double {
        val (size, from) = when {
            x < mouth.x -> mouth.x - band.x to x - band.x
            x > mouth.right -> band.right - mouth.right to band.right - x
            else -> return 0.0
        }
        val p = max(0.0, from / size)
        if (p < NEAR) { val z = NEAR - p; return near[0] - near[1] * z + near[2] * z * z + near[3] * z * z * z }
        val d = band.y - y1 - fall * acos(max(-1.0, 1 - 2 * p)) / PI
        return if (d >= hinge) d else if (d <= -hinge) 0.0 else (d + hinge) * (d + hinge) / (4 * hinge)
    }

    /** The lens of two equal masses, one behind each half, across a free width of W / z. p, v = -1..1 from its middle. */
    private fun across(p: Double, z: Double): Double {
        val q = min(1.0, abs(p))
        val v = q / z + (1 - 1 / z) * q * (DENSITY - 1) / (DENSITY - q * q)
        return if (p < 0) -v else v
    }

    private fun acrossBack(v: Double, z: Double): Double {
        val want = min(1.0, abs(v))
        var lo = 0.0; var hi = 1.0; var p = want
        for (i in 1..40) {
            val d = DENSITY - p * p
            val miss = p / z + (1 - 1 / z) * p * (DENSITY - 1) / d - want
            if (miss > 0) hi = p else lo = p
            if (abs(miss) < 1e-13) break
            p -= miss / (1 / z + (1 - 1 / z) * (DENSITY - 1) * (DENSITY + p * p) / (d * d))
            if (p <= lo || p >= hi) p = (lo + hi) / 2
        }
        return if (v < 0) -p else p
    }

    private fun unstretch(x: Double, y: Double): Double {
        val e = stretch(x)
        if (e <= 0 || y <= y0) return y
        if (y >= y1 + e) return y - e
        val g = e / rise; val want = (y - y0) / rise
        var lo = 0.0; var hi = 1.0; var p = min(1.0, want / (1 + g))
        for (i in 1..12) {
            val miss = p + g * ramp(p) - want
            if (miss > 0) hi = p else lo = p
            if (abs(miss) < 1e-12) break
            p -= miss / (1 + g * PI / 2 * sin(PI * p))
            if (p <= lo || p >= hi) p = (lo + hi) / 2
        }
        return y0 + p * rise
    }

    override fun toSource(x: Double, y: Double): Spot? {
        if (!Box(band.x, y0, band.w, seen).has(x, y) || (y >= band.y && (x < mouth.x || x >= mouth.right))) return null
        val t = unstretch(x, y)
        val (l, r) = sides(t)
        val d = (x - l) / (r - l) - m
        val side = if (d < 0) m else 1 - m
        val v = if (side > 0) side * across(d / side, band.w / (r - l)) else 0.0
        return Spot(band.x + band.w * (m + v), y0 + (t - y0) / (1 - q * (t - y0)))
    }

    override fun toScreen(x: Double, y: Double): Spot? {
        if (!Box(band.x, y0, band.w, all).has(x, y)) return null
        val t = y0 + (y - y0) / (1 + q * (y - y0))
        val (l, r) = sides(t)
        val d = (x - band.x) / band.w - m
        val side = if (d < 0) m else 1 - m
        val at = l + (r - l) * (m + if (side > 0) side * acrossBack(d / side, band.w / (r - l)) else 0.0)
        return Spot(at, t + stretch(at) * ramp((t - y0) / rise))
    }

    override fun uniforms() = none + mapOf("kind" to floatArrayOf(3f), "band" to band.floats(), "mouth" to mouth.floats(),
        "level" to floatArrayOf(y0.toFloat(), y1.toFloat(), y2.toFloat(), hinge.toFloat()),
        "near" to FloatArray(4) { near[it].toFloat() }, "squeeze" to floatArrayOf(q.toFloat()), "middle" to floatArrayOf(m.toFloat()))

    private companion object { const val NEAR = 0.15; const val DENSITY = 1.8 }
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

    private fun norm(x: Double, y: Double): Double {
        val big = max(x, y)
        return if (big == 0.0) 0.0 else big * (1 + (min(x, y) / big).pow(12)).pow(1.0 / 12)
    }

    /** Distance from the pole (1 = edge of outer) and k of the ray. */
    private fun ray(x: Double, y: Double): Pair<Double, Double> {
        val dx = x - cx; val dy = y - cy
        val roomX = if (dx < 0) cx - outer.x else outer.right - cx
        val roomY = if (dy < 0) cy - outer.y else outer.bottom - cy
        val sx = if (bendX && roomX > 0) abs(dx) / roomX else 0.0
        val sy = if (bendY && roomY > 0) abs(dy) / roomY else 0.0
        val rho = norm(sx, sy)
        if (rho < 1e-9) return 0.0 to 0.0
        val a = rho / norm(sx / ax, sy / ay)
        return rho to a * a / ((1 - a) * (1 - a))
    }

    private fun along(x: Double, y: Double, f: Double) =
        Spot(if (bendX) cx + (x - cx) * f else x, if (bendY) cy + (y - cy) * f else y)

    override fun toSource(x: Double, y: Double): Spot? {
        if (!outer.has(x, y) || shape.has(x, y)) return null
        val (rho, k) = ray(x, y)
        if (rho >= 1) return Spot(x, y)
        return along(x, y, if (rho == 0.0) 0.0 else max(0.0, 1 - k * (1 - rho) * (1 - rho) / (rho * rho)))
    }

    override fun toScreen(x: Double, y: Double): Spot? {
        if (!outer.has(x, y)) return null
        val (s, k) = ray(x, y)
        if (s == 0.0) return nearestEdge(x, y)
        if (s >= 1) return Spot(x, y)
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
    "mouth" to FloatArray(4), "level" to FloatArray(4), "near" to FloatArray(4), "squeeze" to FloatArray(1), "middle" to FloatArray(1),
    "shape" to FloatArray(4), "outer" to FloatArray(4), "pole" to FloatArray(2), "share" to FloatArray(2))
