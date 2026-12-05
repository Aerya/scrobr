package com.dw.scrobr

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import java.text.SimpleDateFormat
import java.util.Locale

/** Home-screen "Next up" widget backed by the notification cache. */
class CalendarWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(
        context: Context,
        appWidgetManager: AppWidgetManager,
        appWidgetIds: IntArray,
    ) {
        for (id in appWidgetIds) {
            appWidgetManager.updateAppWidget(id, build(context))
        }
    }

    companion object {
        fun updateAll(context: Context) {
            val manager = AppWidgetManager.getInstance(context) ?: return
            val component = ComponentName(context, CalendarWidgetProvider::class.java)
            val ids = manager.getAppWidgetIds(component)
            for (id in ids) manager.updateAppWidget(id, build(context))
        }

        private fun build(context: Context): RemoteViews {
            val views = RemoteViews(context.packageName, R.layout.calendar_widget)
            views.setTextViewText(R.id.widget_heading, AppLanguage.text(context, "SCROBR · NEXT UP", "SCROBR · À VENIR"))
            val today = SimpleDateFormat("yyyy-MM-dd", Locale.US)
                .format(System.currentTimeMillis())
            val next = CalendarNotificationStore.entries(context)
                .filter { it.releaseDate >= today }
                .sortedBy { it.releaseDate }
                .firstOrNull()
            val intent = Intent(context, MainActivity::class.java)
            val pending = PendingIntent.getActivity(
                context,
                0,
                intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE,
            )
            views.setOnClickPendingIntent(R.id.widget_root, pending)
            if (next == null) {
                views.setTextViewText(R.id.widget_title, AppLanguage.text(context, "Nothing coming up", "Aucune sortie à venir"))
                views.setTextViewText(R.id.widget_subtitle, AppLanguage.text(context, "Follow a show or movie to see it here", "Suivez une série ou un film pour le voir ici"))
                views.setTextViewText(R.id.widget_date, "")
                return views
            }
            val date = runCatching {
                val parsed = SimpleDateFormat("yyyy-MM-dd", Locale.US)
                    .parse(next.releaseDate)
                SimpleDateFormat("EEE, d MMM", AppLanguage.locale(context)).format(parsed!!)
            }.getOrDefault(next.releaseDate)
            val subtitle = (if (next.isMovie && next.subtitle == "Movie release") AppLanguage.text(context, "Movie release", "Sortie du film") else next.subtitle).ifBlank {
                if (next.mediaType == "episode") {
                    "S${next.seasonNumber ?: "?"}E${next.episodeNumber ?: "?"}"
                } else {
                    AppLanguage.text(context, "Movie", "Film")
                }
            }
            views.setTextViewText(R.id.widget_title, next.title)
            views.setTextViewText(R.id.widget_subtitle, subtitle)
            views.setTextViewText(R.id.widget_date, date)
            return views
        }
    }
}
