package com.dw.scrobr

import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import androidx.core.app.NotificationManagerCompat
import org.json.JSONObject

/** Handles "Mark watched" and "Snooze 1h" from release notifications. */
class CalendarNotificationActionReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val key = intent.getStringExtra(CalendarNotificationScheduler.EXTRA_KEY) ?: return
        val entry = CalendarNotificationStore.entries(context).firstOrNull { it.key == key }
            ?: return
        val pending = goAsync()
        Thread {
            try {
                when (intent.action) {
                    ACTION_SNOOZE -> {
                        CalendarNotificationScheduler.scheduleTest(
                            context = context,
                            mediaType = entry.mediaType,
                            title = entry.title,
                            subtitle = entry.subtitle,
                            delaySeconds = 3600,
                        )
                        NotificationLog.add(context, "notification", "snoozed $key for 1h")
                    }
                    ACTION_MARK_WATCHED -> {
                        val body = JSONObject().apply {
                            put("media_type", entry.mediaType)
                            put("tmdb_id", entry.tmdbId)
                            put("completed", true)
                            if (entry.mediaType == "episode") {
                                put("series_tmdb_id", entry.showTmdbId)
                                put("season_number", entry.seasonNumber)
                                put("episode_number", entry.episodeNumber)
                            }
                        }
                        CalendarServerApi.request(
                            context,
                            "POST",
                            "/history",
                            body.toString(),
                        )
                        NotificationLog.add(context, "notification", "marked watched $key")
                    }
                }
                NotificationManagerCompat.from(context)
                    .cancel(CalendarNotificationStore.notificationIdFor(context, entry.key))
            } catch (error: Exception) {
                NotificationLog.add(
                    context,
                    "notification",
                    "action failed: ${error.javaClass.simpleName}",
                    "ERROR",
                )
            } finally {
                pending.finish()
            }
        }.start()
    }

    companion object {
        const val ACTION_MARK_WATCHED = "com.dw.scrobr.MARK_WATCHED"
        const val ACTION_SNOOZE = "com.dw.scrobr.SNOOZE"
    }
}
