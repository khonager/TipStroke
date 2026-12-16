package dev.tipstroke.drawing.android

import android.graphics.Bitmap
import androidx.annotation.Keep
import java.io.ByteArrayOutputStream
import java.io.Closeable
import java.io.File

/** Compatibility entry point for the embedded Flutter module, which also builds standalone. */
@Keep
class LegacyRecordingBridge(source: File, cache: File) : Closeable {
    private val recording = requireNotNull(ProcessRecording.read(source)) { "Missing drawing progress." }
    private val replay = ProcessReplay(recording, cache)

    fun info(): Map<String, Any> = mapOf(
        "width" to recording.width, "height" to recording.height,
        "count" to recording.actionCount, "bytes" to recording.bytes,
        "note" to (recording.stoppedReason ?: ""),
    )

    fun frame(index: Int, edge: Int): ByteArray {
        require(edge in 1..8192)
        val bitmap = replay.frame(index, edge)
        try {
            val bytes = ByteArrayOutputStream()
            check(bitmap.compress(Bitmap.CompressFormat.PNG, 100, bytes)) { "Could not render drawing progress." }
            return bytes.toByteArray()
        } finally {
            bitmap.recycle()
        }
    }

    override fun close() = replay.close()
}
