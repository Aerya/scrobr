package com.dw.scrobr

import android.content.Context
import org.json.JSONObject
import java.io.IOException
import java.net.HttpURLConnection
import java.net.URL

/**
 * TVmaze enrichment for exact episode airtimes.
 *
 * Scrob's calendar (and TMDB) only expose an air *date*. TVmaze publishes an
 * `airstamp` for most episodes, which is a real UTC instant and converts to the
 * phone's local clock correctly. Streaming-only shows are excluded because
 * TVmaze often stores a broadcast slot rather than the service release instant
 * (Disney+ Percy Jackson is four hours off), so those use the date fallback.
 * No key or account is required; only the show's public TVDB id is sent.
 */
object CalendarTvmaze {
    private const val CACHE_KEY = "flutter.scrobr_notification_tvmaze_cache"
    private const val TVDB_CACHE_KEY = "flutter.scrobr_notification_tvdb_cache"
    private const val SHOW_TTL_MS = 24 * 60 * 60 * 1000L
    private const val TVDB_TTL_MS = 7 * 24 * 60 * 60 * 1000L
    private const val TVDB_NEGATIVE_TTL_MS = 24 * 60 * 60 * 1000L
    private const val RATE_LIMIT_MS = 300L
    private const val MAX_CACHE = 300
    private const val UNKNOWN_TIME_MINUTES = 9 * 60

    private data class ShowCache(
        val at: Long,
        val showId: Long?,
        val episodes: Map<String, Long>,
        val webOnly: Boolean,
    )

    /**
     * Fills `exactAt` on stored episode rows. Returns how many rows changed.
     * Failures are logged and never block scheduling the date fallback.
     */
    fun enrich(context: Context): Int {
        if (!CalendarNotificationStore.exactTimesEnabled(context)) {
            NotificationLog.add(context, "tvmaze", "exact times disabled")
            return 0
        }
        val now = System.currentTimeMillis()
        val today = CalendarTime.today()
        // Exact times only matter for near-term alerts. Refreshing just the
        // next week keeps a large calendar from turning every poll into a
        // TVmaze fan-out; later entries fall back until they move closer.
        val horizon = CalendarTime.addDays(today, 7) ?: today
        val candidates = CalendarNotificationStore.entries(context).filter { entry ->
            entry.mediaType == "episode" &&
                entry.firedAt == null &&
                entry.exactAt == null &&
                entry.releaseDate in today..horizon
        }
        if (candidates.isEmpty()) return 0

        val showCache = loadCache(context, CACHE_KEY)
        val tvdbCache = loadCache(context, TVDB_CACHE_KEY)
        val grouped = LinkedHashMap<Long, MutableList<CalendarNotificationEntry>>()
        var unresolved = 0
        var firstError: String? = null

        for (entry in candidates) {
            var tvdbId = entry.showTvdbId
            if (tvdbId == null && entry.showTmdbId != null) {
                tvdbId = resolveTvdbId(
                    context,
                    entry.showTmdbId,
                    tvdbCache,
                    now,
                )
            }
            if (tvdbId == null) {
                unresolved++
                continue
            }
            grouped.getOrPut(tvdbId) { mutableListOf() }.add(entry)
        }

        var updated = 0
        var showsFetched = 0
        var misses = 0

        for ((tvdbId, entries) in grouped) {
            val cached = readShowCache(showCache, tvdbId)
            var webOnly = cached?.webOnly == true
            val episodes = if (cached != null && now - cached.at < SHOW_TTL_MS) {
                cached.episodes
            } else {
                try {
                    val fetched = fetchShow(context, tvdbId, now)
                    showsFetched++
                    webOnly = fetched.webOnly
                    writeShowCache(showCache, tvdbId, fetched)
                    fetched.episodes
                } catch (error: Exception) {
                    if (firstError == null) firstError = short(error)
                    misses += entries.size
                    null
                }
            }
            if (episodes == null) continue
            if (webOnly) {
                // Streaming release times are not reliable on TVmaze. Use the
                // agreed 09:00 local fallback instead of trusting a possibly
                // wrong broadcast slot.
                for (entry in entries) {
                    val fallback = CalendarTime.millisAtLocal(
                        entry.releaseDate,
                        UNKNOWN_TIME_MINUTES,
                    ) ?: continue
                    CalendarNotificationStore.update(
                        context,
                        entry.copy(
                            exactAt = fallback,
                            exactSource = "fallback9",
                            updatedAt = now,
                        ),
                    )
                    updated++
                }
                continue
            }

            for (entry in entries) {
                val season = entry.seasonNumber
                val episode = entry.episodeNumber
                if (season == null || episode == null) {
                    misses++
                    continue
                }
                val airtime = episodes["$season:$episode"]
                if (airtime == null) {
                    misses++
                    continue
                }
                CalendarNotificationStore.update(
                    context,
                    entry.copy(
                        exactAt = airtime,
                        exactSource = "tvmaze",
                        updatedAt = now,
                    ),
                )
                updated++
            }
        }

        saveCache(context, CACHE_KEY, showCache)
        saveCache(context, TVDB_CACHE_KEY, tvdbCache)
        NotificationLog.add(
            context,
            "tvmaze",
            "shows=${grouped.size} fetched=$showsFetched unresolved=$unresolved " +
                "exact=$updated misses=$misses" +
                if (firstError == null) "" else " first_error=$firstError",
            if (firstError == null) "INFO" else "WARN",
        )
        return updated
    }

    private fun fetchShow(context: Context, tvdbId: Long, now: Long): ShowCache {
        // TVmaze allows about 20 requests per 10 seconds. One short pause
        // before each show keeps a large calendar inside that limit.
        sleepBetweenRequests()
        val lookup = httpGet(
            context,
            "https://api.tvmaze.com/lookup/shows?thetvdb=$tvdbId",
        )
            ?: return ShowCache(now, null, emptyMap(), false)
        val root = JSONObject(lookup)
        val showId = root.optLong("id", Long.MIN_VALUE)
            .takeIf { it != Long.MIN_VALUE }
            ?: return ShowCache(now, null, emptyMap(), false)
        val webOnly = root.optJSONObject("network") == null &&
            root.optJSONObject("webChannel") != null

        sleepBetweenRequests()
        val rawEpisodes = httpGet(
            context,
            "https://api.tvmaze.com/shows/$showId/episodes",
        ) ?: return ShowCache(now, showId, emptyMap(), webOnly)
        val array = org.json.JSONArray(rawEpisodes)
        val episodes = mutableMapOf<String, Long>()
        for (index in 0 until array.length()) {
            val value = array.optJSONObject(index) ?: continue
            val season = value.optIntField("season") ?: continue
            val episode = value.optIntField("number") ?: continue
            val airtime = CalendarTime.parseIsoMillis(value.optStringField("airstamp"))
                ?: continue
            episodes["$season:$episode"] = airtime
        }
        return ShowCache(now, showId, episodes, webOnly)
    }

    private fun resolveTvdbId(
        context: Context,
        tmdbId: Long,
        cache: JSONObject,
        now: Long,
    ): Long? {
        val key = tmdbId.toString()
        val existing = cache.optJSONObject(key)
        if (existing != null) {
            val age = now - existing.optLong("at", 0L)
            val ttl = if (existing.optLong("tvdb_id", 0L) > 0) {
                TVDB_TTL_MS
            } else {
                TVDB_NEGATIVE_TTL_MS
            }
            if (age in 0 until ttl) {
                return existing.optLong("tvdb_id", 0L).takeIf { it > 0 }
            }
        }
        val resolved = try {
            CalendarServerApi.fetchShowTvdbId(context, tmdbId)
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "tvdb",
                "show $tmdbId lookup failed: ${short(error)}",
                "WARN",
            )
            return null
        }
        cache.put(
            key,
            JSONObject().apply {
                put("at", now)
                put("tvdb_id", resolved ?: 0L)
            },
        )
        trimCache(cache, MAX_CACHE)
        return resolved
    }

    private fun httpGet(context: Context, url: String): String? {
        val connection = (URL(url).openConnection() as HttpURLConnection).apply {
            requestMethod = "GET"
            connectTimeout = 20_000
            readTimeout = 20_000
            useCaches = false
            instanceFollowRedirects = true
            setRequestProperty("Accept", "application/json")
            setRequestProperty("User-Agent", "Scrobr-Android")
        }
        try {
            val code = connection.responseCode
            if (code == HttpURLConnection.HTTP_NOT_FOUND) return null
            if (code !in 200..299) {
                throw IOException("TVmaze HTTP $code")
            }
            return connection.inputStream.bufferedReader(Charsets.UTF_8).use { it.readText() }
        } finally {
            connection.disconnect()
        }
    }

    private fun sleepBetweenRequests() {
        try {
            Thread.sleep(RATE_LIMIT_MS)
        } catch (_: InterruptedException) {
            Thread.currentThread().interrupt()
        }
    }

    private fun readShowCache(cache: JSONObject, tvdbId: Long): ShowCache? {
        val value = cache.optJSONObject(tvdbId.toString()) ?: return null
        val at = value.optLong("at", 0L)
        if (at <= 0) return null
        val showId = value.optLong("show_id", 0L).takeIf { it > 0 }
        val episodes = mutableMapOf<String, Long>()
        val raw = value.optJSONObject("episodes")
        if (raw != null) {
            for (key in raw.keys()) {
                val airtime = raw.optLong(key, 0L)
                if (airtime > 0) episodes[key] = airtime
            }
        }
        return ShowCache(at, showId, episodes, value.optBoolean("web_only", false))
    }

    private fun writeShowCache(cache: JSONObject, tvdbId: Long, value: ShowCache) {
        val episodes = JSONObject()
        for ((key, airtime) in value.episodes) episodes.put(key, airtime)
        cache.put(
            tvdbId.toString(),
            JSONObject().apply {
                put("at", value.at)
                put("show_id", value.showId ?: 0L)
                put("web_only", value.webOnly)
                put("episodes", episodes)
            },
        )
        trimCache(cache, MAX_CACHE)
    }

    private fun loadCache(context: Context, key: String): JSONObject {
        val raw = CalendarNotificationStore.prefs(context).getString(key, null)
            ?: return JSONObject()
        return try {
            JSONObject(raw)
        } catch (error: Exception) {
            NotificationLog.add(
                context,
                "tvmaze",
                "cache reset: ${error.javaClass.simpleName}",
                "WARN",
            )
            JSONObject()
        }
    }

    private fun saveCache(context: Context, key: String, value: JSONObject) {
        CalendarNotificationStore.prefs(context)
            .edit()
            .putString(key, value.toString())
            .commit()
    }

    private fun trimCache(cache: JSONObject, max: Int) {
        if (cache.length() <= max) return
        val oldest = cache.keys().asSequence()
            .sortedBy { cache.optJSONObject(it)?.optLong("at", 0L) ?: 0L }
            .take(cache.length() - max)
            .toList()
        for (key in oldest) cache.remove(key)
    }

    private fun short(error: Exception): String =
        (error.message ?: error.javaClass.simpleName)
            .replace('\n', ' ')
            .take(160)
}

private fun JSONObject.optIntField(key: String): Int? =
    if (!has(key) || isNull(key)) null else optInt(key)

private fun JSONObject.optStringField(key: String): String? =
    if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotBlank() }
