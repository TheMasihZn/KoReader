// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

/** One input → output story: a notification's life, plus the app it led to. */
class Chain(val events: MutableList<EventRecord>) {
    val start get() = events.first().time
    val head: EventRecord
        get() = events.firstOrNull { it.kind == Kind.POSTED || it.kind == Kind.SEEN || it.kind == Kind.TOAST }
            ?: events.first()

    fun outcome(): String {
        val opened = events.lastOrNull { it.kind == Kind.APP_OPENED }
        if (opened != null && events.size > 1) return "tapped → opened ${opened.appLabel}"
        if (events.size == 1 && events[0].kind == Kind.APP_OPENED) return "app came to the front"
        if (events.size == 1 && events[0].kind == Kind.TOAST) return "toast"
        val removed = events.lastOrNull { it.kind == Kind.REMOVED } ?: return "still showing"
        return "removed: ${removed.reason}"
    }
}

/** Links raw records into chains: posted → updated → removed → app opened. */
object Linker {
    private const val SEEN_WINDOW = 3_000L
    private const val OPEN_WINDOW = 6_000L

    fun link(all: List<EventRecord>): List<Chain> {
        val chains = ArrayList<Chain>()
        val open = HashMap<String, Chain>()        // device|key → live notification
        val lastRemovedClick = ArrayList<Chain>()  // chains whose last step was a tap

        for (r in all) {
            when (r.kind) {
                Kind.POSTED -> Chain(mutableListOf(r)).also { chains += it; open["${r.device}|${r.key}"] = it }
                Kind.UPDATED -> {
                    val c = open["${r.device}|${r.key}"]
                    if (c != null) c.events += r
                    else Chain(mutableListOf(r)).also { chains += it; open["${r.device}|${r.key}"] = it }
                }
                Kind.REMOVED -> {
                    val c = open.remove("${r.device}|${r.key}") ?: Chain(mutableListOf()).also { chains += it }
                    c.events += r
                    if (r.reason == "click") lastRemovedClick += c
                }
                Kind.SEEN -> {
                    // same notification seen through accessibility: attach to the nearest listener post
                    val match = chains.asReversed().take(50).firstOrNull { c ->
                        c.events.any {
                            (it.kind == Kind.POSTED || it.kind == Kind.UPDATED) && it.device == r.device &&
                                it.packageName == r.packageName && kotlin.math.abs(it.time - r.time) <= SEEN_WINDOW
                        }
                    }
                    if (match != null) match.events += r else chains += Chain(mutableListOf(r))
                }
                Kind.APP_OPENED -> {
                    val match = lastRemovedClick.asReversed().firstOrNull { c ->
                        val rem = c.events.last()
                        rem.device == r.device && r.time - rem.time in 0..OPEN_WINDOW
                    }
                    if (match != null) {
                        match.events += r
                        lastRemovedClick.remove(match)
                    } else chains += Chain(mutableListOf(r))
                }
                else -> chains += Chain(mutableListOf(r))
            }
        }
        chains.forEach { c -> c.events.sortBy { it.time } }
        return chains.filter { it.events.isNotEmpty() }.sortedBy { it.start }
    }
}
