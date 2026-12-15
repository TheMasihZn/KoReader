package org.koreader.launcher.voice

import android.annotation.SuppressLint
import android.media.AudioFormat
import android.media.AudioRecord
import android.media.MediaRecorder
import android.util.Log
import kotlin.math.log10
import kotlin.math.max
import kotlin.math.sqrt

/**
 * Reads the microphone and keeps only how loud it is right now: nothing is stored or sent.
 *
 * 16 kHz mono, frames of 512 samples (32 ms). For each frame the RMS level in dBFS (x10, so
 * -900..0) and four band energies (crude, from first differences: low ... high) are published
 * in volatile fields that KOReader's Lua side polls through MainActivity.voiceLevel().
 */
object VoiceMeter {
    private const val TAG = "VoiceMeter"
    private const val RATE = 16000
    private const val FRAME = 512

    @Volatile var levelDb10: Int = -900
        private set
    /** Four bands, each 0..1000, packed as b0 | b1<<10 | b2<<20 (b3 is the overall level). */
    @Volatile var bands: Int = 0
        private set
    @Volatile var running = false
        private set

    private var thread: Thread? = null
    /** The recorder the thread reads from; stop() calls stop() on it so a blocked read() returns. */
    @Volatile private var current: AudioRecord? = null

    @SuppressLint("MissingPermission") // checked by the caller (VoiceService)
    @Synchronized
    fun start(): Boolean {
        if (running) return true
        // A previous thread that has not finished yet must end before a new recorder is opened.
        thread?.let { if (it.isAlive) it.join(2000) }
        if (thread?.isAlive == true) return false
        val min = AudioRecord.getMinBufferSize(RATE, AudioFormat.CHANNEL_IN_MONO, AudioFormat.ENCODING_PCM_16BIT)
        if (min <= 0) return false
        val record = try {
            AudioRecord(MediaRecorder.AudioSource.VOICE_RECOGNITION, RATE, AudioFormat.CHANNEL_IN_MONO,
                AudioFormat.ENCODING_PCM_16BIT, max(min, FRAME * 4))
        } catch (e: Exception) {
            Log.e(TAG, "no AudioRecord: $e")
            return false
        }
        if (record.state != AudioRecord.STATE_INITIALIZED) {
            record.release()
            return false
        }
        running = true
        current = record
        thread = Thread({ loop(record) }, "voice-meter").apply { start() }
        Log.i(TAG, "listening")
        return true
    }

    @Synchronized
    fun stop() {
        running = false
        // Unblock a read() that waits for audio (mic taken by another app, focus lost): without this the
        // thread could still be inside native AudioRecord code when the process ends, which aborted with
        // "pthread_mutex_lock called on a destroyed mutex" in thread voice-meter (2026-12-15 09:14).
        current?.let { runCatching { it.stop() } }
        val t = thread
        t?.join(2000)
        if (t?.isAlive == true) Log.w(TAG, "voice-meter thread did not end in 2 s")
        else thread = null
        levelDb10 = -900
        bands = 0
        Log.i(TAG, "stopped")
    }

    private fun loop(record: AudioRecord) {
        val buf = ShortArray(FRAME)
        try {
            record.startRecording()
            while (running) {
                val n = record.read(buf, 0, FRAME)
                if (n <= 0) continue
                var sum = 0.0
                var d1 = 0.0
                var d2 = 0.0
                var prev = 0.0
                var prevD = 0.0
                for (i in 0 until n) {
                    val s = buf[i] / 32768.0
                    sum += s * s
                    val d = s - prev
                    d1 += d * d
                    val dd = d - prevD
                    d2 += dd * dd
                    prev = s
                    prevD = d
                }
                val rms = sqrt(sum / n)
                levelDb10 = (200.0 * log10(max(rms, 1e-5))).toInt().coerceIn(-900, 0) // 10 * 20 log10
                // Crude spectral tilt: energy, first and second differences ~ low, mid, high.
                fun scale(e: Double): Int = (((10.0 * log10(max(e / n, 1e-9))) + 90.0) * 11.0).toInt().coerceIn(0, 1000)
                bands = scale(sum) or (scale(d1) shl 10) or (scale(d2) shl 20)
            }
        } catch (e: Exception) {
            Log.e(TAG, "read failed: $e")
        } finally {
            runCatching { record.stop() }
            runCatching { record.release() }
            if (current === record) current = null
            running = false
        }
    }
}
