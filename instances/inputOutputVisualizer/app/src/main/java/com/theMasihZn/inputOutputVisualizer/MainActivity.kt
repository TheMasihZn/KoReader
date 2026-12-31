// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

import android.app.Activity
import android.app.AlertDialog
import android.app.NotificationManager
import android.content.ComponentName
import android.content.Intent
import android.os.Bundle
import android.provider.Settings
import android.view.View
import android.view.ViewGroup.LayoutParams.MATCH_PARENT
import android.view.ViewGroup.LayoutParams.WRAP_CONTENT
import android.widget.ArrayAdapter
import android.widget.Button
import android.widget.FrameLayout
import android.widget.LinearLayout
import android.widget.ListView
import android.widget.ScrollView
import android.widget.TextView
import android.widget.Toast
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

class MainActivity : Activity() {
    private lateinit var status: TextView
    private lateinit var list: ListView
    private lateinit var map: TimelineView
    private var chains: List<Chain> = emptyList()
    private val askedThisRun = HashSet<String>()
    private val time = SimpleDateFormat("dd MMM HH:mm:ss", Locale.getDefault())

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        val root = LinearLayout(this).apply { orientation = LinearLayout.VERTICAL }
        status = TextView(this).apply { setPadding(24, 16, 24, 8) }
        val bar = LinearLayout(this)
        fun button(text: String, action: () -> Unit) =
            bar.addView(Button(this).apply { this.text = text; setOnClickListener { action() } },
                LinearLayout.LayoutParams(0, WRAP_CONTENT, 1f))
        button("List") { show(list) }
        button("Map") { show(map) }
        button("Export") { export() }
        button("Import") {
            startActivityForResult(Intent(Intent.ACTION_OPEN_DOCUMENT).apply {
                addCategory(Intent.CATEGORY_OPENABLE); type = "*/*"
            }, IMPORT)
        }
        button("Access") { askedThisRun.clear(); openMissingAccess(force = true) }

        list = ListView(this).apply {
            setOnItemClickListener { _, _, pos, _ -> showDetail(chains.asReversed()[pos]) }
        }
        map = TimelineView(this).apply { onChainTap = { showDetail(it) } }
        val stack = FrameLayout(this).apply { addView(list); addView(map) }
        root.addView(status)
        root.addView(bar)
        root.addView(stack, LinearLayout.LayoutParams(MATCH_PARENT, 0, 1f))
        setContentView(root)
        show(map)
    }

    override fun onResume() {
        super.onResume()
        EventStore.onAppend = { reload() }
        reload()
        openMissingAccess(force = false)
    }

    override fun onPause() {
        super.onPause()
        EventStore.onAppend = null
    }

    private fun show(v: View) {
        list.visibility = if (v === list) View.VISIBLE else View.GONE
        map.visibility = if (v === map) View.VISIBLE else View.GONE
    }

    private fun reload() {
        chains = Linker.link(EventStore.loadAll(this))
        map.chains = chains
        list.adapter = ArrayAdapter(this, android.R.layout.simple_list_item_1, chains.asReversed().map { row(it) })
        val a = if (accessibilityOn()) "on" else "OFF"
        val l = if (listenerOn()) "on" else "OFF"
        status.text = "${EventStore.deviceName(this)} · accessibility $a · listener $l · ${chains.size} chains"
    }

    private fun row(c: Chain): String {
        val h = c.head
        val body = listOf(h.title, h.text).filter { it.isNotBlank() }.joinToString(" — ")
        return "${time.format(Date(c.start))}  ${h.appLabel}\n$body\n→ ${c.outcome()}   [${h.device}]"
    }

    private fun showDetail(c: Chain) {
        val sb = StringBuilder("INPUT → OUTPUT: ${c.outcome()}\n")
        for (e in c.events) {
            sb.append("\n── ${e.kind.uppercase()} (${e.source}) ──\n")
            fun f(name: String, v: String) { if (v.isNotBlank()) sb.append("$name: $v\n") }
            f("time", time.format(Date(e.time)))
            f("device", e.device)
            f("app", "${e.appLabel} (${e.packageName})")
            f("title", e.title); f("text", e.text); f("big text", e.bigText); f("sub text", e.subText)
            f("category", e.category); f("channel", e.channel); f("group", e.group)
            f("actions", e.actions.joinToString(", ")); f("reason", e.reason)
            if (e.postTime > 0) f("posted at", time.format(Date(e.postTime)))
            if (e.ongoing) f("ongoing", "yes")
            f("key", e.key)
        }
        val tv = TextView(this).apply { text = sb; setTextIsSelectable(true); setPadding(40, 24, 40, 24) }
        AlertDialog.Builder(this).setView(ScrollView(this).apply { addView(tv) })
            .setPositiveButton("Close", null).show()
    }

    private fun export() {
        runCatching { EventStore.export(this) }
            .onSuccess { Toast.makeText(this, "Saved to Downloads/inputOutputVisualizer/$it", Toast.LENGTH_LONG).show() }
            .onFailure { Toast.makeText(this, "Export failed: ${it.message}", Toast.LENGTH_LONG).show() }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        val uri = data?.data ?: return
        if (requestCode == IMPORT && resultCode == RESULT_OK) {
            runCatching { EventStore.import(this, uri) }
                .onSuccess { Toast.makeText(this, "Imported $it records", Toast.LENGTH_LONG).show(); reload() }
                .onFailure { Toast.makeText(this, "Import failed: ${it.message}", Toast.LENGTH_LONG).show() }
        }
    }

    private fun accessibilityOn(): Boolean {
        val s = Settings.Secure.getString(contentResolver, Settings.Secure.ENABLED_ACCESSIBILITY_SERVICES) ?: return false
        val me = ComponentName(this, NotificationWatcher::class.java)
        return s.split(':').any { ComponentName.unflattenFromString(it) == me }
    }

    private fun listenerOn(): Boolean =
        getSystemService(NotificationManager::class.java)
            .isNotificationListenerAccessGranted(ComponentName(this, NotificationListener::class.java))

    /** Missing access → open that settings page right away, no question asked. */
    private fun openMissingAccess(force: Boolean) {
        if (!accessibilityOn() && (force || "a" !in askedThisRun)) {
            askedThisRun += "a"
            startActivity(Intent(Settings.ACTION_ACCESSIBILITY_SETTINGS))
            return
        }
        if (!listenerOn() && (force || "l" !in askedThisRun)) {
            askedThisRun += "l"
            val detail = Intent(Settings.ACTION_NOTIFICATION_LISTENER_DETAIL_SETTINGS).putExtra(
                Settings.EXTRA_NOTIFICATION_LISTENER_COMPONENT_NAME,
                ComponentName(this, NotificationListener::class.java).flattenToString()
            )
            runCatching { startActivity(detail) }
                .onFailure { startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS)) }
        }
    }

    companion object { private const val IMPORT = 1 }
}
