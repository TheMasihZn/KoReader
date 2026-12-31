// UniOS, by Masih Zarafshan (مسیح زرافشان), father of this kind of operating system
package com.theMasihZn.inputOutputVisualizer

import android.content.ContentValues
import android.content.Context
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.MediaStore
import android.provider.Settings
import org.json.JSONObject
import java.io.File

/**
 * Append-only JSON-lines log. Lines are only ever added, never edited or deleted.
 * Other devices' logs are imported as separate files and merged on read.
 */
object EventStore {
    private val lock = Any()
    private val main = Handler(Looper.getMainLooper())

    @Volatile
    var onAppend: (() -> Unit)? = null

    fun deviceName(c: Context): String =
        Settings.Global.getString(c.contentResolver, Settings.Global.DEVICE_NAME)
            ?.takeIf { it.isNotBlank() } ?: "${Build.MANUFACTURER} ${Build.MODEL}"

    fun localFile(c: Context) = File(c.filesDir, "events.jsonl")
    private fun importDir(c: Context) = File(c.filesDir, "imported").apply { mkdirs() }

    fun append(c: Context, r: EventRecord) {
        synchronized(lock) { localFile(c).appendText(r.toJson().toString() + "\n") }
        main.post { onAppend?.invoke() }
    }

    private fun readFile(f: File): List<EventRecord> =
        if (!f.exists()) emptyList()
        else f.readLines().mapNotNull { line ->
            if (line.isBlank()) null
            else runCatching { EventRecord.fromJson(JSONObject(line)) }.getOrNull()
        }

    fun loadAll(c: Context): List<EventRecord> {
        val all = ArrayList<EventRecord>()
        synchronized(lock) { all += readFile(localFile(c)) }
        importDir(c).listFiles()?.forEach { all += readFile(it) }
        return all.distinctBy { it.id }.sortedBy { it.time }
    }

    /** Copies this device's log to Downloads/inputOutputVisualizer/. Returns the file name. */
    fun export(c: Context): String {
        val safeDevice = deviceName(c).replace(Regex("[^A-Za-z0-9.]"), "")
        val name = "$safeDevice-${System.currentTimeMillis()}.jsonl"
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, name)
            put(MediaStore.Downloads.MIME_TYPE, "application/octet-stream")
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS + "/inputOutputVisualizer")
        }
        val uri = c.contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: error("could not create the export file")
        c.contentResolver.openOutputStream(uri)!!.use { out ->
            synchronized(lock) {
                val f = localFile(c)
                if (f.exists()) f.inputStream().use { it.copyTo(out) }
            }
        }
        return name
    }

    /** Imports another device's exported log. Returns how many records it holds. */
    fun import(c: Context, uri: Uri): Int {
        val target = File(importDir(c), "import-${System.currentTimeMillis()}.jsonl")
        c.contentResolver.openInputStream(uri)!!.use { input ->
            target.outputStream().use { input.copyTo(it) }
        }
        return readFile(target).size
    }
}
