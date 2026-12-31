// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

import android.service.notification.NotificationListenerService
import android.service.notification.StatusBarNotification

/** Full-detail layer: every post, update and removal (with why it was removed). */
class NotificationListener : NotificationListenerService() {
    // last content signature per notification key, so progress bars don't flood the log
    private val lastSignature = HashMap<String, String>()

    override fun onListenerConnected() {
        activeNotifications?.forEach { lastSignature[it.key] = signature(it) }
    }

    override fun onNotificationPosted(sbn: StatusBarNotification) {
        val sig = signature(sbn)
        val previous = lastSignature[sbn.key]
        if (previous == sig) return
        lastSignature[sbn.key] = sig
        val kind = if (previous == null) Kind.POSTED else Kind.UPDATED
        EventStore.append(
            this,
            NotificationReader.build(this, sbn.notification, sbn.packageName, kind, "listener", sbn.key, sbn.postTime)
        )
    }

    override fun onNotificationRemoved(sbn: StatusBarNotification, rankingMap: RankingMap, reason: Int) {
        lastSignature.remove(sbn.key)
        EventStore.append(
            this,
            NotificationReader.build(
                this, sbn.notification, sbn.packageName, Kind.REMOVED, "listener",
                sbn.key, sbn.postTime, NotificationReader.reasonName(reason)
            )
        )
    }

    private fun signature(sbn: StatusBarNotification): String {
        val e = sbn.notification.extras
        return "${e.getCharSequence("android.title")}|${e.getCharSequence("android.text")}|${e.getCharSequence("android.bigText")}"
    }
}
