// Reads the cases that check.js writes, one step per line, and answers each with a line of JSON.
package org.koreader.kos

fun main() {
    println(KeyboardLens.SHADER); println("=====")
    var lens: KeyboardLens? = null
    for (line in generateSequence(::readLine)) {
        val name = line.substringBefore(' '); val v = line.substringAfter(' ').split(' ').map { it.toDouble() }
        fun box(i: Int) = Box(v[i], v[i + 1], v[i + 2], v[i + 3])
        if (name == "gap" || name == "hole" || name == "bridge") {
            lens = if (name == "bridge") KeyboardLens.bridge(box(0), box(4), v[8]) else if (name == "gap") KeyboardLens.gap(box(0), (4 until v.size step 4).map(::box)) else KeyboardLens.hole(box(0), box(4))
            println(lens?.uniforms()?.entries?.joinToString(",", "{", "}") { (k, a) -> "\"$k\":[${a.joinToString(",")}]" } ?: "null")
        } else {
            val p = if (name == "toScreen") lens?.toScreen(v[0], v[1]) else lens?.toSource(v[0], v[1])
            println(p?.let { "[${it.x},${it.y}]" } ?: "null")
        }
    }
}
