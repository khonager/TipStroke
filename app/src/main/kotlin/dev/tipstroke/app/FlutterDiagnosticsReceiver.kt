package dev.tipstroke.app

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.os.Bundle
import dev.tipstroke.drawing.android.LocalDiagnostics

/** The optional Flutter AAR can use the host's existing diagnostics queue. */
class FlutterDiagnosticsReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val pending = goAsync()
        fun finish(report: String? = null) {
            pending.setResultExtras(Bundle().apply {
                putBoolean("handled", true)
                putString("report", report)
            })
            pending.finish()
        }
        when (intent.action) {
            "readEditorLog" -> LocalDiagnostics.readReport { finish(it) }
            "clearEditorLog" -> LocalDiagnostics.clear { finish() }
            "recordEditorError" -> {
                intent.getStringExtra("event")?.let { LocalDiagnostics.record(it.take(8192)) }
                finish()
            }
            else -> pending.finish()
        }
    }
}
