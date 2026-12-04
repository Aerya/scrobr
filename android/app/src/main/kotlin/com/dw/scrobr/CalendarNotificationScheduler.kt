package com.dw.scrobr

import android.app.AlarmManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.os.Build
import androidx.work.Configuration
import androidx.work.Constraints
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.WorkManager
import java.util.UUID
import java.util.concurrent.TimeUnit

/**
 * Owns the six-hour calendar refresh chain and one AlarmManager alarm per
 * release. Date-only releases fire at the configured time (09:00 by default)
 * in the phone's zone; exact TVmaze timestamps are already instants.
 */
object CalendarNotificationScheduler {
    const val ENABLED_KEY = "flutter.scrobr_calendar_notifications"
    const val WORK_NAME = "scrobr_calendar_notifications"
    const val ALARM_ACTION = "com.dw.scrobr.CALENDAR_RELEASE"
    const val EXTRA_KEY = "calendar_notification_key"
    const val EXTRA_ID = "calendar_notification_id"

    private const val REFRESH_INTERVAL_MS = 6 * 60 * 60 * 1000L
    private const val CATCH_UP_DELAY_MS = 60_000L
    private const val CATCH_UP_WINDOW_MS = 15 * 60 * 1000L
    private const val MAX_HORIZON_MS = 15L * 24 * 60 * 60 * 1000L

    private fun workManager(context: Context): WorkManager {
        if (!WorkManager.isInitialized()) {
            WorkManager.initialize(context, Configuration.Builder().build())
        }
        return WorkManager.getInstance(context)
    }

    fun setEnabled(context: Context, enabled: Boolean) {
        CalendarNotificationStore.prefs(context)
            .edit()
            .putBoolean(ENABLED_KEY, enabled)
            .commit()
        if (enabled) {
            NotificationLog.add(context, "scheduler", "feature enabled")
            rescheduleAll(context)
            runNow(context)
        } else {
            NotificationLog.add(context, "scheduler", "feature disabled")
            cancelAllAlarms(context)
            workManager(context).cancelUniqueWork(WORK_NAME)
        }
    }

    /** Called on app launch so alarms lost to a force-stop/update return. */
    fun ensureScheduled(context: Context) {
        if (!CalendarNotificationStore.enabled(context)) return
        rescheduleAll(context)
        enqueueWork(context, REFRESH_INTERVAL_MS, ExistingWorkPolicy.KEEP)
    }

    fun scheduleNext(context: Context, append: Boolean) {
        if (!CalendarNotificationStore.enabled(context)) {
            workManager(context).cancelUniqueWork(WORK_NAME)
            return
        }
        enqueueWork(
            context,
            REFRESH_INTERVAL_MS,
            if (append) ExistingWorkPolicy.APPEND_OR_REPLACE else ExistingWorkPolicy.REPLACE,
        )
    }

    fun runNow(context: Context) {
        if (!CalendarNotificationStore.enabled(context)) return
        enqueueWork(context, 0L, ExistingWorkPolicy.REPLACE)
    }

    private fun enqueueWork(
        context: Context,
        delayMillis: Long,
        policy: ExistingWorkPolicy,
    ) {
        val request = OneTimeWorkRequestBuilder<CalendarNotificationWorker>()
            .setInitialDelay(delayMillis.coerceAtLeast(0L), TimeUnit.MILLISECONDS)
            .setConstraints(
                Constraints.Builder()
                    .setRequiredNetworkType(NetworkType.CONNECTED)
                    .build(),
            )
            .addTag(WORK_NAME)
            .build()
        workManager(context).enqueueUniqueWork(WORK_NAME, policy, request)
    }

    /**
     * Recomputes every pending alarm. Returns the number of entries that have
     * a future fire time. Safe to call after a timezone change, app launch or
     * any data sync.
     */
    fun rescheduleAll(context: Context): Int {
        val now = System.currentTimeMillis()
        val desired = LinkedHashMap<String, FirePlan>()
        for (entry in CalendarNotificationStore.entries(context)) {
            if (!CalendarNotificationStore.categoryEnabled(context, entry.mediaType)) {
                continue
            }
            if (entry.firedAt != null) continue
            val plan = firePlanOrNull(context, entry, now) ?: continue
            desired[entry.key] = plan
        }

        val scheduled = CalendarNotificationStore.scheduled(context)
        val exactAvailable = canScheduleExact(context)
        for ((key, alarm) in scheduled.toList()) {
            val target = desired[key]
            val stale = when {
                target == null -> true
                target.catchUp ->
                    // Keep an in-flight catch-up alarm instead of moving it
                    // another minute on every app resume/sync.
                    !alarm.catchUp ||
                        alarm.at <= now ||
                        alarm.exact != exactAvailable
                else -> target.at != alarm.at ||
                    alarm.exact != exactAvailable ||
                    alarm.catchUp
            }
            if (stale) {
                cancelAlarm(context, alarm)
                scheduled.remove(key)
            }
        }

        for ((key, plan) in desired) {
            if (scheduled.containsKey(key)) continue
            val notificationId = CalendarNotificationStore.notificationIdFor(context, key)
            val exact = scheduleAlarm(context, key, notificationId, plan.at)
            scheduled[key] = CalendarNotificationStore.ScheduledAlarm(
                key = key,
                at = plan.at,
                exact = exact,
                notificationId = notificationId,
                catchUp = plan.catchUp,
            )
        }

        CalendarNotificationStore.saveScheduled(context, scheduled)
        NotificationLog.add(
            context,
            "scheduler",
            "rescheduled=${desired.size} exact=${if (exactAvailable) "yes" else "no"} " +
                "fallback=${CalendarNotificationStore.fallbackMinutes(context)} " +
                "tz=${java.util.TimeZone.getDefault().id} " +
                "from=${CalendarNotificationStore.entries(context).size}",
        )
        return desired.size
    }

    /**
     * The epoch an entry should fire at, or null when it is already past.
     * Date-only releases that passed the configured time *today* get one
     * short catch-up alarm (within 15 minutes), so a worker that runs hours
     * later does not post a stale notification at an arbitrary time.
     */
    data class FirePlan(val at: Long, val catchUp: Boolean)

    fun fireAtOrNull(
        context: Context,
        entry: CalendarNotificationEntry,
        now: Long = System.currentTimeMillis(),
    ): Long? = firePlanOrNull(context, entry, now)?.at

    fun firePlanOrNull(
        context: Context,
        entry: CalendarNotificationEntry,
        now: Long = System.currentTimeMillis(),
    ): FirePlan? {
        val exactUsable = entry.exactAt != null &&
            (entry.exactSource != "tvmaze" ||
                CalendarNotificationStore.exactTimesEnabled(context))
        if (exactUsable) {
            val exact = entry.exactAt!!
            return if (exact > now && exact - now <= MAX_HORIZON_MS) {
                FirePlan(exact, catchUp = false)
            } else {
                null
            }
        }

        val fallback = CalendarTime.millisAtLocal(
            entry.releaseDate,
            CalendarNotificationStore.fallbackMinutes(context),
        ) ?: return null
        if (fallback > now) {
            return if (fallback - now <= MAX_HORIZON_MS) {
                FirePlan(fallback, catchUp = false)
            } else {
                null
            }
        }

        val today = CalendarTime.today()
        val elapsed = now - fallback
        if (entry.releaseDate == today && elapsed in 0L..CATCH_UP_WINDOW_MS) {
            return FirePlan(now + CATCH_UP_DELAY_MS, catchUp = true)
        }
        return null
    }

    fun canScheduleExact(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.S) return true
        return context.getSystemService(AlarmManager::class.java)
            ?.canScheduleExactAlarms() == true
    }

    private fun scheduleAlarm(
        context: Context,
        key: String,
        notificationId: Int,
        at: Long,
    ): Boolean {
        val pending = pendingIntent(context, key, notificationId)
        val manager = context.getSystemService(AlarmManager::class.java)
            ?: return false
        val exact = canScheduleExact(context)
        return try {
            if (exact) {
                manager.setExactAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    at,
                    pending,
                )
                true
            } else {
                manager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    at,
                    pending,
                )
                false
            }
        } catch (error: SecurityException) {
            NotificationLog.add(
                context,
                "scheduler",
                "exact alarm denied, using inexact: ${error.message ?: "SecurityException"}",
                "WARN",
            )
            try {
                manager.setAndAllowWhileIdle(
                    AlarmManager.RTC_WAKEUP,
                    at,
                    pending,
                )
            } catch (fallbackError: Exception) {
                NotificationLog.add(
                    context,
                    "scheduler",
                    "alarm failed: ${fallbackError.javaClass.simpleName}",
                    "ERROR",
                )
            }
            false
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "scheduler",
                "alarm failed: ${error.javaClass.simpleName}",
                "ERROR",
            )
            false
        }
    }

    private fun cancelAlarm(
        context: Context,
        alarm: CalendarNotificationStore.ScheduledAlarm,
    ) {
        val pending = pendingIntent(context, alarm.key, alarm.notificationId)
        context.getSystemService(AlarmManager::class.java)?.cancel(pending)
        pending.cancel()
    }

    private fun pendingIntent(
        context: Context,
        key: String,
        notificationId: Int,
    ): PendingIntent {
        val intent = Intent(context, CalendarNotificationReceiver::class.java).apply {
            action = ALARM_ACTION
            putExtra(EXTRA_KEY, key)
            putExtra(EXTRA_ID, notificationId)
        }
        return PendingIntent.getBroadcast(
            context,
            notificationId,
            intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
    }

    fun cancelAllAlarms(context: Context) {
        val scheduled = CalendarNotificationStore.scheduled(context)
        for (alarm in scheduled.values) cancelAlarm(context, alarm)
        CalendarNotificationStore.clearScheduled(context)
    }

    /** Schedules a test through the real alarm receiver. Returns the fire time. */
    fun scheduleTest(
        context: Context,
        mediaType: String,
        title: String,
        subtitle: String,
        delaySeconds: Int,
    ): Long {
        val now = System.currentTimeMillis()
        val at = now + delaySeconds.coerceAtLeast(0).toLong() * 1000L
        val movie = mediaType == "movie"
        val entry = CalendarNotificationEntry(
            key = "test:${UUID.randomUUID()}",
            mediaType = if (movie) "movie" else "episode",
            title = title,
            subtitle = subtitle,
            releaseDate = CalendarTime.dateString(at),
            exactAt = at,
            exactSource = "test",
            origin = CalendarNotificationStore.ORIGIN_TEST,
            updatedAt = now,
        )
        CalendarNotificationStore.put(context, entry)
        val notificationId = CalendarNotificationStore.notificationIdFor(
            context,
            entry.key,
        )
        val exact = scheduleAlarm(context, entry.key, notificationId, at)
        val scheduled = CalendarNotificationStore.scheduled(context)
        scheduled[entry.key] = CalendarNotificationStore.ScheduledAlarm(
            key = entry.key,
            at = at,
            exact = exact,
            notificationId = notificationId,
        )
        CalendarNotificationStore.saveScheduled(context, scheduled)
        NotificationLog.add(
            context,
            "test",
            "scheduled $mediaType at ${CalendarTime.format(at)} exact=$exact",
        )
        return at
    }

    fun cancelTests(context: Context) {
        val tests = CalendarNotificationStore.tests(context)
        val scheduled = CalendarNotificationStore.scheduled(context)
        for (entry in tests) {
            scheduled[entry.key]?.let { cancelAlarm(context, it) }
            scheduled.remove(entry.key)
            CalendarNotificationStore.remove(context, entry.key)
        }
        CalendarNotificationStore.saveScheduled(context, scheduled)
        NotificationLog.add(context, "test", "cancelled ${tests.size} test alarms")
    }
}
