package com.dw.scrobr

import android.content.Context
import androidx.work.Worker
import androidx.work.WorkerParameters
import java.util.TimeZone

/**
 * Six-hourly refresh: pull the calendar, merge it into the native store, ask
 * TVmaze for exact episode airtimes, then reschedule every alarm. The server
 * cache is only force-refreshed when it is older than the poll interval.
 */
class CalendarNotificationWorker(
    context: Context,
    params: WorkerParameters,
) : Worker(context, params) {
    override fun doWork(): Result {
        val context = applicationContext
        if (!CalendarNotificationStore.enabled(context)) {
            return Result.success()
        }
        NotificationLog.add(
            context,
            "worker",
            "refresh start tz=${TimeZone.getDefault().id} " +
                "fallback=${CalendarNotificationStore.fallbackMinutes(context)}",
        )
        return try {
            val json = CalendarServerApi.fetchCalendar(context)
            val serverEntries = CalendarNotificationParser.parseCalendar(json)
            val failedFetches = CalendarNotificationParser.failedFetches(json)
            if (failedFetches > 0) {
                // A partial calendar would otherwise delete still-valid rows.
                CalendarNotificationStore.putAll(
                    context,
                    serverEntries,
                    CalendarNotificationStore.ORIGIN_SERVER,
                )
                NotificationLog.add(
                    context,
                    "worker",
                    "partial calendar (failed=$failedFetches), keeping old rows",
                    "WARN",
                )
            } else {
                CalendarNotificationStore.upsert(
                    context,
                    serverEntries,
                    CalendarNotificationStore.ORIGIN_SERVER,
                )
            }
            val exact = CalendarTvmaze.enrich(context)
            CalendarNotificationStore.prune(context)
            val scheduled = CalendarNotificationScheduler.rescheduleAll(context)
            CalendarNotificationStore.recordSync(context)
            NotificationLog.add(
                context,
                "worker",
                "refresh done server=${serverEntries.size} exact=$exact " +
                    "scheduled=$scheduled total=${CalendarNotificationStore.entries(context).size}",
            )
            Result.success()
        } catch (error: Exception) {
            val message = (error.message ?: error.javaClass.simpleName)
                .replace('\n', ' ')
                .take(300)
            CalendarNotificationStore.recordError(context, message)
            NotificationLog.add(context, "worker", "refresh failed: $message", "ERROR")
            Result.failure()
        } finally {
            if (CalendarNotificationStore.enabled(context)) {
                CalendarNotificationScheduler.scheduleNext(context, append = true)
            }
        }
    }
}
