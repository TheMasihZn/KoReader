// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

import android.accessibilityservice.AccessibilityService
import android.app.Notification
import android.view.accessibility.AccessibilityEvent
import java.util.UUID

/** Accessibility layer: notification + toast events, and which app comes to the front. */
class NotificationWatcher : AccessibilityService() {
    private var lastForeground = ""

    private val ignored = setOf(
        "com.android.systemui",
        "com.samsung.android.honeyboard",
        "com.google.android.inputmethod.latin",
    )

    override fun onAccessibilityEvent(event: AccessibilityEvent) {
        val pkg = event.packageName?.toString() ?: return
        when (event.eventType) {
            AccessibilityEvent.TYPE_NOTIFICATION_STATE_CHANGED -> {
                @Suppress("DEPRECATION")
                val n = event.parcelableData as? Notification
                val kind = if (n == null) Kind.TOAST else Kind.SEEN
                val fallback = event.text.joinToString(" ")
                EventStore.append(this, NotificationReader.build(this, n, pkg, kind, "accessibility", fallbackText = fallback))
            }
            AccessibilityEvent.TYPE_WINDOW_STATE_CHANGED -> {
                if (pkg in ignored || pkg == lastForeground) return
                lastForeground = pkg
                if (pkg == packageName) return
                EventStore.append(
                    this,
                    EventRecord(
                        id = UUID.randomUUID().toString(),
                        time = System.currentTimeMillis(),
                        device = EventStore.deviceName(this),
                        source = "accessibility",
                        kind = Kind.APP_OPENED,
                        packageName = pkg,
                        appLabel = NotificationReader.appLabel(this, pkg),
                        title = event.className?.toString() ?: "",
                    )
                )
            }
        }
    }

    override fun onInterrupt() {}
}
