package com.dw.scrobr

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject

/**
 * Durable store for release entries, scheduled alarm metadata and the small
 * id counters. Every write is committed because a WorkManager process can be
 * killed immediately after [Worker] returns.
 */
object CalendarNotificationStore {
    const val ORIGIN_APP = "app"
    const val ORIGIN_SERVER = "server"
    const val ORIGIN_TEST = "test"

    private const val PREFS = "FlutterSharedPreferences"
    private const val ENTRIES_KEY = "flutter.scrobr_notification_entries"
    private const val SCHEDULED_KEY = "flutter.scrobr_notification_scheduled"
    private const val IDS_KEY = "flutter.scrobr_notification_ids"
    private const val NEXT_ID_KEY = "flutter.scrobr_notification_next_id"
    const val LAST_SYNC_KEY = "flutter.scrobr_notification_last_sync"
    const val LAST_ERROR_KEY = "flutter.scrobr_notification_last_error"
    private const val MAX_ENTRIES = 400
    private const val MAX_IDS = 400
    private const val DAY_MS = 24 * 60 * 60 * 1000L

    data class ScheduledAlarm(
        val key: String,
        val at: Long,
        val exact: Boolean,
        val notificationId: Int,
        val catchUp: Boolean = false,
    ) {
        fun toJson(): JSONObject = JSONObject().apply {
            put("at", at)
            put("exact", exact)
            put("id", notificationId)
            put("catch_up", catchUp)
        }

        companion object {
            fun fromJson(key: String, value: JSONObject): ScheduledAlarm? {
                val at = value.optLong("at", Long.MIN_VALUE)
                if (at == Long.MIN_VALUE) return null
                return ScheduledAlarm(
                    key = key,
                    at = at,
                    exact = value.optBoolean("exact", false),
                    notificationId = value.optInt("id", 0),
                    catchUp = value.optBoolean("catch_up", false),
                )
            }
        }
    }

    fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    fun enabled(context: Context): Boolean =
        prefs(context).getBoolean(
            CalendarNotificationScheduler.ENABLED_KEY,
            false,
        )

    fun fallbackMinutes(context: Context): Int =
        prefs(context)
            .getLong("flutter.scrobr_notification_minutes", 9L * 60)
            .toInt()
            .coerceIn(0, 24 * 60 - 1)

    fun exactTimesEnabled(context: Context): Boolean =
        prefs(context).getBoolean("flutter.scrobr_notification_exact", true)

    fun categoryEnabled(context: Context, mediaType: String): Boolean {
        val key = if (mediaType == "movie") {
            "flutter.scrobr_notify_movies"
        } else {
            "flutter.scrobr_notify_shows"
        }
        return prefs(context).getBoolean(key, true)
    }

    fun entries(context: Context): List<CalendarNotificationEntry> {
        val raw = prefs(context).getString(ENTRIES_KEY, null) ?: return emptyList()
        return try {
            val array = JSONArray(raw)
            buildList {
                for (index in 0 until array.length()) {
                    val item = array.optJSONObject(index) ?: continue
                    CalendarNotificationEntry.fromJson(item)?.let(::add)
                }
            }
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "store",
                "could not read entries: ${error.javaClass.simpleName}",
                "ERROR",
            )
            emptyList()
        }
    }

    private fun save(context: Context, entries: List<CalendarNotificationEntry>) {
        val array = JSONArray()
        for (entry in entries) array.put(entry.toJson())
        prefs(context).edit().putString(ENTRIES_KEY, array.toString()).commit()
        runCatching { CalendarWidgetProvider.updateAll(context) }
    }

    /** Replaces all rows from one source, preserving fired markers. */
    fun upsert(
        context: Context,
        incoming: List<CalendarNotificationEntry>,
        origin: String,
    ) {
        val current = entries(context).associateBy { it.key }.toMutableMap()
        val freshKeys = incoming.map { it.key }.toSet()
        current.entries.removeAll { (key, entry) ->
            entry.origin == origin && key !in freshKeys
        }
        mergeInto(current, incoming, origin)
        save(context, current.values.toList())
    }

    /**
     * Adds/updates rows without deleting missing ones. Used when a source was
     * only partially fetched (for example, followed-show details failed), so a
     * transient network error cannot silently drop valid alarms.
     */
    fun putAll(
        context: Context,
        incoming: List<CalendarNotificationEntry>,
        origin: String,
    ) {
        val current = entries(context).associateBy { it.key }.toMutableMap()
        mergeInto(current, incoming, origin)
        save(context, current.values.toList())
    }

    private fun mergeInto(
        current: MutableMap<String, CalendarNotificationEntry>,
        incoming: List<CalendarNotificationEntry>,
        origin: String,
    ) {
        val now = System.currentTimeMillis()
        for (entry in incoming) {
            val old = current[entry.key]
            val sameRelease = old != null && old.releaseDate == entry.releaseDate
            current[entry.key] = entry.copy(
                origin = origin,
                exactAt = entry.exactAt ?: if (sameRelease) old?.exactAt else null,
                exactSource = entry.exactSource
                    ?: if (sameRelease) old?.exactSource else null,
                firedAt = if (sameRelease) old?.firedAt else null,
                updatedAt = now,
            )
        }
    }

    /** Inserts or replaces one row without touching any other origin. */
    fun put(context: Context, entry: CalendarNotificationEntry) {
        val current = entries(context).associateBy { it.key }.toMutableMap()
        current[entry.key] = entry
        save(context, current.values.toList())
    }

    fun update(context: Context, entry: CalendarNotificationEntry) {
        put(context, entry)
    }

    fun find(context: Context, key: String): CalendarNotificationEntry? =
        entries(context).firstOrNull { it.key == key }

    fun remove(context: Context, key: String) {
        val current = entries(context).filterNot { it.key == key }
        save(context, current)
    }

    fun markFired(context: Context, key: String, at: Long = System.currentTimeMillis()) {
        val entry = find(context, key) ?: return
        put(context, entry.copy(firedAt = at))
    }

    fun prune(context: Context, now: Long = System.currentTimeMillis()) {
        val today = CalendarTime.today()
        val cutoff = CalendarTime.addDays(today, -2) ?: "0000-00-00"
        val kept = entries(context).filterNot { entry ->
            val tooOld = entry.releaseDate < cutoff
            val firedLongAgo =
                entry.firedAt != null && now - entry.firedAt > 2 * DAY_MS
            val staleTest = entry.origin == ORIGIN_TEST &&
                (entry.firedAt != null || now - entry.updatedAt > 12 * 60 * 60 * 1000L)
            tooOld || firedLongAgo || staleTest
        }.sortedBy { it.releaseDate }
        val bounded = if (kept.size > MAX_ENTRIES) kept.takeLast(MAX_ENTRIES) else kept
        save(context, bounded)
    }

    fun scheduled(context: Context): LinkedHashMap<String, ScheduledAlarm> {
        val result = LinkedHashMap<String, ScheduledAlarm>()
        val raw = prefs(context).getString(SCHEDULED_KEY, null) ?: return result
        try {
            val objectValue = JSONObject(raw)
            for (key in objectValue.keys()) {
                val value = objectValue.optJSONObject(key) ?: continue
                ScheduledAlarm.fromJson(key, value)?.let { result[key] = it }
            }
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "store",
                "could not read scheduled alarms: ${error.javaClass.simpleName}",
                "ERROR",
            )
        }
        return result
    }

    fun saveScheduled(
        context: Context,
        scheduled: Map<String, ScheduledAlarm>,
    ) {
        val objectValue = JSONObject()
        for ((key, alarm) in scheduled) objectValue.put(key, alarm.toJson())
        prefs(context).edit().putString(SCHEDULED_KEY, objectValue.toString()).commit()
    }

    fun removeScheduled(context: Context, key: String) {
        val scheduled = scheduled(context)
        scheduled.remove(key)
        saveScheduled(context, scheduled)
    }

    fun clearScheduled(context: Context) {
        prefs(context).edit().remove(SCHEDULED_KEY).commit()
    }

    /** Stable notification id for a key, with a collision probe. */
    fun notificationIdFor(context: Context, key: String): Int {
        val prefs = prefs(context)
        val ids = try {
            JSONObject(prefs.getString(IDS_KEY, "{}") ?: "{}")
        } catch (_: Exception) {
            JSONObject()
        }
        if (ids.has(key)) return ids.optInt(key)
        val used = mutableSetOf<Int>()
        for (usedKey in ids.keys()) used.add(ids.optInt(usedKey))
        var candidate = prefs.getLong(NEXT_ID_KEY, 5000L).toInt()
        var attempts = 0
        while ((used.contains(candidate) || candidate <= 0) && attempts < 10_000) {
            candidate = if (candidate >= 2_000_000_000) 5000 else candidate + 1
            attempts++
        }
        ids.put(key, candidate)
        // Keep the id map bounded too; ids for pruned entries are harmless but
        // SharedPreferences should not grow forever.
        if (ids.length() > MAX_IDS) {
            val keep = mutableSetOf<String>()
            for (entry in entries(context).takeLast(MAX_IDS)) keep.add(entry.key)
            val trimmed = JSONObject()
            for (usedKey in ids.keys()) {
                if (usedKey in keep || ids.optInt(usedKey) == candidate) {
                    trimmed.put(usedKey, ids.optInt(usedKey))
                }
            }
            prefs.edit()
                .putString(IDS_KEY, trimmed.toString())
                .putLong(NEXT_ID_KEY, (candidate + 1).toLong())
                .commit()
        } else {
            prefs.edit()
                .putString(IDS_KEY, ids.toString())
                .putLong(NEXT_ID_KEY, (candidate + 1).toLong())
                .commit()
        }
        return candidate
    }

    fun lastSyncAt(context: Context): Long =
        prefs(context).getLong(LAST_SYNC_KEY, 0L)

    fun lastError(context: Context): String? =
        prefs(context).getString(LAST_ERROR_KEY, null)?.takeIf { it.isNotBlank() }

    fun recordSync(context: Context) {
        prefs(context)
            .edit()
            .putLong(LAST_SYNC_KEY, System.currentTimeMillis())
            .remove(LAST_ERROR_KEY)
            .commit()
    }

    fun recordError(context: Context, error: String) {
        prefs(context)
            .edit()
            .putString(LAST_ERROR_KEY, error.take(300))
            .commit()
    }

    fun tests(context: Context): List<CalendarNotificationEntry> =
        entries(context).filter { it.origin == ORIGIN_TEST }
}
