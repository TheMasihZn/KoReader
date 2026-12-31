// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

import org.json.JSONArray
import org.json.JSONObject

/** What kind of moment one record is. */
object Kind {
    const val POSTED = "posted"        // listener: notification appeared (input)
    const val UPDATED = "updated"      // listener: same notification changed
    const val REMOVED = "removed"      // listener: notification left (output, with reason)
    const val SEEN = "seen"            // accessibility: notification event
    const val TOAST = "toast"          // accessibility: toast (notification event with no Notification)
    const val APP_OPENED = "appOpened" // accessibility: an app came to the front (output)
}

/** One line of the append-only log. Every field is kept, nothing is dropped. */
data class EventRecord(
    val id: String,
    val time: Long,
    val device: String,
    val source: String,
    val kind: String,
    val packageName: String,
    val appLabel: String,
    val key: String = "",
    val title: String = "",
    val text: String = "",
    val bigText: String = "",
    val subText: String = "",
    val category: String = "",
    val channel: String = "",
    val group: String = "",
    val actions: List<String> = emptyList(),
    val reason: String = "",
    val postTime: Long = 0L,
    val ongoing: Boolean = false,
) {
    val lane: String get() = "$device · $appLabel"

    fun toJson(): JSONObject = JSONObject()
        .put("id", id).put("time", time).put("device", device)
        .put("source", source).put("kind", kind)
        .put("packageName", packageName).put("appLabel", appLabel)
        .put("key", key).put("title", title).put("text", text)
        .put("bigText", bigText).put("subText", subText)
        .put("category", category).put("channel", channel).put("group", group)
        .put("actions", JSONArray(actions)).put("reason", reason)
        .put("postTime", postTime).put("ongoing", ongoing)

    companion object {
        fun fromJson(o: JSONObject): EventRecord {
            val a = o.optJSONArray("actions")
            val actions = if (a == null) emptyList() else List(a.length()) { a.optString(it) }
            return EventRecord(
                id = o.optString("id"),
                time = o.optLong("time"),
                device = o.optString("device"),
                source = o.optString("source"),
                kind = o.optString("kind"),
                packageName = o.optString("packageName"),
                appLabel = o.optString("appLabel"),
                key = o.optString("key"),
                title = o.optString("title"),
                text = o.optString("text"),
                bigText = o.optString("bigText"),
                subText = o.optString("subText"),
                category = o.optString("category"),
                channel = o.optString("channel"),
                group = o.optString("group"),
                actions = actions,
                reason = o.optString("reason"),
                postTime = o.optLong("postTime"),
                ongoing = o.optBoolean("ongoing"),
            )
        }
    }
}
