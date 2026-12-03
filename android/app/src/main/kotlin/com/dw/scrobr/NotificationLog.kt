package com.dw.scrobr

import android.content.Context
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale

/**
 * Small persistent ring buffer for the notification pipeline.
 *
 * SharedPreferences is enough here: logs are diagnostic, bounded and read only
 * from the settings test lab. Never write tokens, headers or full API bodies.
 */
object NotificationLog {
    private const val PREFS = "FlutterSharedPreferences"
    private const val KEY = "flutter.scrobr_notification_logs"
    private const val MAX_LINES = 500

    @Synchronized
    fun add(context: Context, tag: String, message: String, level: String = "INFO") {
        val safe = message.replace('\n', ' ').replace('\r', ' ').trim().take(500)
        val stamp = SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSSZ", Locale.US)
            .format(Date())
        val line = "$stamp | $level | $tag | $safe"
        val prefs = prefs(context)
        val lines = (prefs.getString(KEY, "") ?: "")
            .split('\n')
            .filter { it.isNotBlank() }
            .toMutableList()
        lines.add(line)
        while (lines.size > MAX_LINES) lines.removeAt(0)
        prefs.edit().putString(KEY, lines.joinToString("\n")).commit()
    }

    fun read(context: Context): String =
        prefs(context).getString(KEY, "") ?: ""

    fun clear(context: Context) {
        prefs(context).edit().remove(KEY).commit()
    }

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
}
