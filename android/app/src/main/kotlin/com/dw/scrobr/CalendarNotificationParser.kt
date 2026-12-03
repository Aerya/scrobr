package com.dw.scrobr

import org.json.JSONObject

/** Converts Scrob's /calendar payload into notification entries. */
object CalendarNotificationParser {
    private val datePattern = Regex("""^\d{4}-\d{2}-\d{2}""")

    fun parseCalendar(
        json: String,
        origin: String = CalendarNotificationStore.ORIGIN_SERVER,
    ): List<CalendarNotificationEntry> {
        val root = JSONObject(json)
        val calendar = root.optJSONObject("calendar") ?: root
        val entries = calendar.optJSONArray("entries") ?: return emptyList()
        val result = mutableListOf<CalendarNotificationEntry>()
        for (index in 0 until entries.length()) {
            val value = entries.optJSONObject(index) ?: continue
            parseEntry(value, origin)?.let(result::add)
        }
        return result
    }

    fun parseEntry(
        value: JSONObject,
        origin: String,
    ): CalendarNotificationEntry? {
        val mediaType = inferMediaType(value)
        val rawDate = value.optString("air_date")
            .ifBlank { value.optString("release_date") }
        val releaseDate = normalizeDate(rawDate) ?: return null
        val movie = mediaType == "movie"
        val title = (
            if (movie) {
                value.optString("title").ifBlank { value.optString("show_title") }
            } else {
                value.optString("show_title").ifBlank { value.optString("title") }
            }
            ).trim()
        if (title.isEmpty()) return null

        val season = value.optIntOrNull("season_number")
        val episode = value.optIntOrNull("episode_number")
        val episodeName = value.optString("episode_name")
            .ifBlank { value.optString("name") }
            .trim()
        val exactAt = CalendarTime.parseIsoMillis(rawDate)
        val showTmdbId = value.optLongOrNull("show_tmdb_id")
        val showTvdbId = value.optLongOrNull("show_tvdb_id")
        val tmdbId = value.optLongOrNull("tmdb_id")

        return CalendarNotificationEntry(
            key = keyFor(
                mediaType = mediaType,
                title = title,
                releaseDate = releaseDate,
                tmdbId = tmdbId,
                showTmdbId = showTmdbId,
                showTvdbId = showTvdbId,
                season = season,
                episode = episode,
            ),
            mediaType = mediaType,
            title = title,
            subtitle = if (movie) {
                "Movie release"
            } else {
                episodeSubtitle(season, episode, episodeName)
            },
            releaseDate = releaseDate,
            exactAt = exactAt,
            exactSource = if (exactAt == null) null else "server",
            tmdbId = tmdbId,
            showTmdbId = showTmdbId,
            showTvdbId = showTvdbId,
            seasonNumber = season,
            episodeNumber = episode,
            posterPath = value.optString("poster_path").takeIf { it.isNotBlank() },
            origin = origin,
            updatedAt = System.currentTimeMillis(),
        )
    }

    /** Provider failures in Scrob's payload mean shows may be missing. */
    fun failedFetches(json: String): Int = try {
        val root = JSONObject(json)
        val calendar = root.optJSONObject("calendar")
        root.optInt("failed_fetches", calendar?.optInt("failed_fetches", 0) ?: 0)
    } catch (_: Exception) {
        0
    }

    fun parseComputedAt(json: String): Long? = try {
        val root = JSONObject(json)
        val raw = root.optString("computed_at")
            .ifBlank { root.optJSONObject("calendar")?.optString("computed_at").orEmpty() }
        CalendarTime.parseIsoMillis(raw)
    } catch (_: Exception) {
        null
    }

    fun inferMediaType(value: JSONObject): String {
        val explicit = value.optString("media_type")
        if (explicit == "movie" || explicit == "episode") return explicit
        val hasEpisodeShape = value.has("show_tmdb_id") ||
            value.has("show_tvdb_id") ||
            value.has("season_number") ||
            value.has("episode_number")
        return if (hasEpisodeShape) "episode" else "movie"
    }

    /** Same identity rules as the Dart planner, so updates replace rows. */
    fun keyFor(
        mediaType: String,
        title: String,
        releaseDate: String,
        tmdbId: Long?,
        showTmdbId: Long?,
        showTvdbId: Long?,
        season: Int?,
        episode: Int?,
    ): String {
        if (mediaType == "movie") {
            return "movie:${tmdbId ?: slug(title)}"
        }
        val showId = showTmdbId ?: showTvdbId
        if (showId != null && season != null && episode != null) {
            return "episode:$showId:$season:$episode"
        }
        return "episode:${slug(title)}:$releaseDate:$season:$episode"
    }

    fun slug(value: String): String {
        val normalized = value.lowercase()
            .replace(Regex("[^a-z0-9]+"), "-")
            .trim('-')
        if (normalized.isEmpty()) return "unknown"
        return if (normalized.length <= 80) normalized else normalized.substring(0, 80)
    }

    private fun episodeSubtitle(
        season: Int?,
        episode: Int?,
        name: String,
    ): String {
        val code = if (season != null && episode != null) {
            String.format(java.util.Locale.US, "S%02dE%02d", season, episode)
        } else {
            ""
        }
        return when {
            code.isNotEmpty() && name.isNotEmpty() -> "$code · $name"
            code.isNotEmpty() -> code
            name.isNotEmpty() -> name
            else -> "New episode"
        }
    }

    private fun normalizeDate(value: String): String? {
        val trimmed = value.trim()
        if (datePattern.containsMatchIn(trimmed)) return trimmed.substring(0, 10)
        val millis = CalendarTime.parseIsoMillis(trimmed) ?: return null
        return CalendarTime.dateString(millis)
    }
}

private fun JSONObject.optLongOrNull(key: String): Long? =
    if (!has(key) || isNull(key)) null else optLong(key)

private fun JSONObject.optIntOrNull(key: String): Int? =
    if (!has(key) || isNull(key)) null else optInt(key)
