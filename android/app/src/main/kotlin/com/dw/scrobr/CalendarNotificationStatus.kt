package com.dw.scrobr

import android.content.Context
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationManagerCompat
import java.util.TimeZone

/** Snapshot consumed by Settings → Notification test lab. */
object CalendarNotificationStatus {
    fun snapshot(context: Context): Map<String, Any?> {
        val now = System.currentTimeMillis()
        val scheduled = CalendarNotificationStore.scheduled(context)
        val upcoming = CalendarNotificationStore.entries(context)
            .asSequence()
            .filter { it.firedAt == null }
            .mapNotNull { entry ->
                val at = scheduled[entry.key]?.at
                    ?: CalendarNotificationScheduler.fireAtOrNull(context, entry, now)
                    ?: return@mapNotNull null
                mapOf(
                    "key" to entry.key,
                    "media_type" to entry.mediaType,
                    "title" to entry.title,
                    "subtitle" to entry.subtitle,
                    "release_date" to entry.releaseDate,
                    "at" to at,
                    "exact" to isExact(context, entry),
                    "source" to (entry.exactSource ?: entry.origin),
                )
            }
            .sortedBy { it["at"] as? Long ?: 0L }
            .take(12)
            .toList()

        val lastError = CalendarNotificationStore.lastError(context)
        val needsSignIn = lastError != null &&
            (lastError.contains("401") || lastError.contains("unauthorized", true))

        return mapOf(
            "enabled" to CalendarNotificationStore.enabled(context),
            "permission" to CalendarNotifier.hasPermission(context),
            "notifications_enabled" to
                NotificationManagerCompat.from(context).areNotificationsEnabled(),
            "exact_alarm_required" to (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S),
            "exact_alarm_allowed" to CalendarNotificationScheduler.canScheduleExact(context),
            "fallback_minutes" to CalendarNotificationStore.fallbackMinutes(context),
            "exact_episode_times" to CalendarNotificationStore.exactTimesEnabled(context),
            "time_zone" to TimeZone.getDefault().id,
            "scheduled_count" to CalendarNotificationStore.scheduled(context).size,
            "last_sync_at" to CalendarNotificationStore.lastSyncAt(context),
            "last_error" to lastError,
            "needs_sign_in" to needsSignIn,
            "upcoming" to upcoming,
            "channel_importance" to CalendarNotifier.channelImportance(context),
            "battery_optimizations_ignored" to isIgnoringBatteryOptimizations(context),
            "now" to now,
        )
    }

    fun scheduled(context: Context): List<Map<String, Any?>> {
        val entries = CalendarNotificationStore.entries(context).associateBy { it.key }
        return CalendarNotificationStore.scheduled(context)
            .values
            .sortedBy { it.at }
            .map { alarm ->
                val entry = entries[alarm.key]
                mapOf(
                    "key" to alarm.key,
                    "title" to (entry?.title ?: alarm.key),
                    "subtitle" to (entry?.subtitle ?: ""),
                    "at" to alarm.at,
                    "exact" to alarm.exact,
                    "source" to (entry?.origin ?: "unknown"),
                )
            }
    }

    private fun isExact(context: Context, entry: CalendarNotificationEntry): Boolean =
        entry.exactAt != null &&
            (entry.exactSource != "tvmaze" ||
                CalendarNotificationStore.exactTimesEnabled(context))

    private fun isIgnoringBatteryOptimizations(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        val power = context.getSystemService(PowerManager::class.java) ?: return false
        return power.isIgnoringBatteryOptimizations(context.packageName)
    }
}
