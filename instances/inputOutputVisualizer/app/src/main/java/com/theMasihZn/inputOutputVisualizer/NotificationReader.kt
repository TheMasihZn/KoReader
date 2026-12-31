// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

import android.app.Notification
import android.content.Context
import android.service.notification.NotificationListenerService as L
import java.util.UUID

/** Turns a Notification into a record, detail by detail. Shared by both watchers. */
object NotificationReader {
    private fun cs(x: Any?): String = x?.toString() ?: ""

    fun appLabel(c: Context, pkg: String): String = runCatching {
        val pm = c.packageManager
        pm.getApplicationLabel(pm.getApplicationInfo(pkg, 0)).toString()
    }.getOrDefault(pkg)

    fun build(
        c: Context,
        n: Notification?,
        pkg: String,
        kind: String,
        source: String,
        key: String = "",
        postTime: Long = 0L,
        reason: String = "",
        fallbackText: String = "",
    ): EventRecord {
        val e = n?.extras
        var big = cs(e?.getCharSequence(Notification.EXTRA_BIG_TEXT))
        if (big.isEmpty()) {
            // inbox-style notifications keep their lines here
            big = e?.getCharSequenceArray(Notification.EXTRA_TEXT_LINES)?.joinToString("\n") ?: ""
        }
        return EventRecord(
            id = UUID.randomUUID().toString(),
            time = System.currentTimeMillis(),
            device = EventStore.deviceName(c),
            source = source,
            kind = kind,
            packageName = pkg,
            appLabel = appLabel(c, pkg),
            key = key,
            title = cs(e?.getCharSequence(Notification.EXTRA_TITLE)),
            text = cs(e?.getCharSequence(Notification.EXTRA_TEXT)).ifEmpty { fallbackText },
            bigText = big,
            subText = cs(e?.getCharSequence(Notification.EXTRA_SUB_TEXT)),
            category = n?.category ?: "",
            channel = n?.channelId ?: "",
            group = n?.group ?: "",
            actions = n?.actions?.map { cs(it.title) } ?: emptyList(),
            reason = reason,
            postTime = postTime,
            ongoing = n != null && (n.flags and Notification.FLAG_ONGOING_EVENT) != 0,
        )
    }

    fun reasonName(r: Int): String = when (r) {
        L.REASON_CLICK -> "click"
        L.REASON_CANCEL -> "dismissed by you"
        L.REASON_CANCEL_ALL -> "clear all"
        L.REASON_APP_CANCEL -> "cancelled by app"
        L.REASON_APP_CANCEL_ALL -> "app cancelled all"
        L.REASON_LISTENER_CANCEL -> "cancelled by a listener"
        L.REASON_LISTENER_CANCEL_ALL -> "listener cancelled all"
        L.REASON_GROUP_SUMMARY_CANCELED -> "group summary cancelled"
        L.REASON_GROUP_OPTIMIZATION -> "group optimization"
        L.REASON_PACKAGE_CHANGED -> "app changed"
        L.REASON_PACKAGE_SUSPENDED -> "app suspended"
        L.REASON_PACKAGE_BANNED -> "app notifications blocked"
        L.REASON_CHANNEL_BANNED -> "channel blocked"
        L.REASON_USER_STOPPED -> "user stopped"
        L.REASON_PROFILE_TURNED_OFF -> "profile turned off"
        L.REASON_UNAUTOBUNDLED -> "unbundled"
        L.REASON_SNOOZED -> "snoozed"
        L.REASON_TIMEOUT -> "timed out"
        L.REASON_ERROR -> "error"
        else -> "reason $r"
    }
}
