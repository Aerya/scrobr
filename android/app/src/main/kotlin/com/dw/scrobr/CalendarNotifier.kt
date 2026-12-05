package com.dw.scrobr

import android.Manifest
import android.annotation.SuppressLint
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat

/** Builds and posts one notification per released item. */
object CalendarNotifier {
    const val CHANNEL_ID = "scrobr_calendar_releases"
    private const val OPEN_ACTION = "com.dw.scrobr.CALENDAR_RELEASE_OPEN"

    fun createChannel(context: Context) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val channel = NotificationChannel(
            CHANNEL_ID,
            AppLanguage.text(context, "Calendar releases", "Sorties du calendrier"),
            NotificationManager.IMPORTANCE_DEFAULT,
        ).apply {
            description = AppLanguage.text(context, "One alert per episode or movie on its release date", "Une alerte par épisode ou film à sa date de sortie")
            setShowBadge(true)
        }
        context.getSystemService(NotificationManager::class.java)
            ?.createNotificationChannel(channel)
    }

    fun hasPermission(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU ||
            ContextCompat.checkSelfPermission(
                context,
                Manifest.permission.POST_NOTIFICATIONS,
            ) == PackageManager.PERMISSION_GRANTED

    @SuppressLint("MissingPermission")
    fun post(
        context: Context,
        entry: CalendarNotificationEntry,
        test: Boolean = false,
    ): Boolean {
        createChannel(context)
        if (!test && !CalendarNotificationStore.categoryEnabled(context, entry.mediaType)) {
            NotificationLog.add(context, "notifier", "skipped disabled category ${entry.mediaType}")
            return false
        }
        val manager = NotificationManagerCompat.from(context)
        if (!manager.areNotificationsEnabled()) {
            NotificationLog.add(
                context,
                "notifier",
                "post blocked: notifications are disabled for the app",
                "ERROR",
            )
            return false
        }
        if (!hasPermission(context)) {
            NotificationLog.add(
                context,
                "notifier",
                "post blocked: POST_NOTIFICATIONS is not granted",
                "ERROR",
            )
            return false
        }

        val notificationId = CalendarNotificationStore.notificationIdFor(context, entry.key)
        val title = if (entry.title.isBlank()) {
            if (entry.isMovie) AppLanguage.text(context, "New movie", "Nouveau film") else AppLanguage.text(context, "New episode", "Nouvel épisode")
        } else {
            entry.title
        }
        val displayTitle = if (test) "Test · $title" else title
        val text = (if (entry.isMovie && entry.subtitle == "Movie release") AppLanguage.text(context, "Movie release", "Sortie du film") else entry.subtitle).ifBlank {
            if (entry.isMovie) AppLanguage.text(context, "Movie release", "Sortie du film") else AppLanguage.text(context, "New episode", "Nouvel épisode")
        }
        val whenMillis = entry.exactAt
            ?: CalendarTime.millisAtLocal(
                entry.releaseDate,
                CalendarNotificationStore.fallbackMinutes(context),
            )
            ?: System.currentTimeMillis()

        val contentIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or
                Intent.FLAG_ACTIVITY_CLEAR_TOP or
                Intent.FLAG_ACTIVITY_SINGLE_TOP
            action = OPEN_ACTION
            putExtra(CalendarNotificationScheduler.EXTRA_KEY, entry.key)
            putExtra("media_type", entry.mediaType)
            putExtra("tmdb_id", entry.tmdbId)
            putExtra("show_tmdb_id", entry.showTmdbId)
            putExtra("season_number", entry.seasonNumber)
            putExtra("episode_number", entry.episodeNumber)
        }
        val pending = PendingIntent.getActivity(
            context,
            notificationId,
            contentIntent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
        )
        fun actionPending(action: String, offset: Int): PendingIntent {
            val intent = Intent(context, CalendarNotificationActionReceiver::class.java).apply {
                this.action = action
                putExtra(CalendarNotificationScheduler.EXTRA_KEY, entry.key)
            }
            return PendingIntent.getBroadcast(
                context,
                notificationId + offset,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
        }

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.drawable.ic_stat_calendar)
            .setContentTitle(displayTitle)
            .setContentText(text)
            .setStyle(
                NotificationCompat.BigTextStyle()
                    .bigText("$displayTitle\n$text"),
            )
            .setContentIntent(pending)
            .setAutoCancel(true)
            .setCategory(NotificationCompat.CATEGORY_REMINDER)
            .setPriority(NotificationCompat.PRIORITY_DEFAULT)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setWhen(whenMillis)
            .setShowWhen(true)
            .addAction(
                R.drawable.ic_stat_calendar,
                AppLanguage.text(context, "Mark watched", "Marquer comme vu"),
                actionPending(CalendarNotificationActionReceiver.ACTION_MARK_WATCHED, 1),
            )
            .addAction(
                R.drawable.ic_stat_calendar,
                AppLanguage.text(context, "Snooze 1h", "Reporter de 1 h"),
                actionPending(CalendarNotificationActionReceiver.ACTION_SNOOZE, 2),
            )
            .build()

        return try {
            manager.notify(notificationId, notification)
            NotificationLog.add(
                context,
                "notifier",
                "posted id=$notificationId test=$test key=${entry.key} at=${CalendarTime.format(whenMillis)}",
            )
            true
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "notifier",
                "notify failed: ${error.javaClass.simpleName}",
                "ERROR",
            )
            false
        }
    }

    fun channelImportance(context: Context): Int =
        context.getSystemService(NotificationManager::class.java)
            ?.getNotificationChannel(CHANNEL_ID)
            ?.importance
            ?: 0

    fun openNotificationSettings(context: Context) {
        val intent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).apply {
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        }
        try {
            context.startActivity(intent)
        } catch (_: Exception) {
            val fallback = Intent(
                Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
                Uri.parse("package:${context.packageName}"),
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            context.startActivity(fallback)
        }
    }
}
