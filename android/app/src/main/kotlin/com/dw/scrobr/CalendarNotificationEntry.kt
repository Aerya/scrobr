package com.dw.scrobr

import org.json.JSONObject

/** One episode or movie release that can become an alarm. */
data class CalendarNotificationEntry(
    val key: String,
    val mediaType: String,
    val title: String,
    val subtitle: String,
    val releaseDate: String,
    val exactAt: Long? = null,
    val exactSource: String? = null,
    val tmdbId: Long? = null,
    val showTmdbId: Long? = null,
    val showTvdbId: Long? = null,
    val seasonNumber: Int? = null,
    val episodeNumber: Int? = null,
    val posterPath: String? = null,
    val origin: String = CalendarNotificationStore.ORIGIN_SERVER,
    val updatedAt: Long = System.currentTimeMillis(),
    val firedAt: Long? = null,
) {
    val isMovie: Boolean get() = mediaType == "movie"

    fun toJson(): JSONObject = JSONObject().apply {
        put("key", key)
        put("media_type", mediaType)
        put("title", title.take(200))
        put("subtitle", subtitle.take(240))
        put("release_date", releaseDate)
        put("exact_at", exactAt ?: JSONObject.NULL)
        put("exact_source", exactSource ?: JSONObject.NULL)
        put("tmdb_id", tmdbId ?: JSONObject.NULL)
        put("show_tmdb_id", showTmdbId ?: JSONObject.NULL)
        put("show_tvdb_id", showTvdbId ?: JSONObject.NULL)
        put("season_number", seasonNumber ?: JSONObject.NULL)
        put("episode_number", episodeNumber ?: JSONObject.NULL)
        put("poster_path", posterPath ?: JSONObject.NULL)
        put("origin", origin)
        put("updated_at", updatedAt)
        put("fired_at", firedAt ?: JSONObject.NULL)
    }

    companion object {
        fun fromJson(value: JSONObject): CalendarNotificationEntry? {
            val key = value.optString("key").takeIf { it.isNotBlank() } ?: return null
            val releaseDate = value.optString("release_date").take(10)
            if (releaseDate.length != 10) return null
            val title = value.optString("title").takeIf { it.isNotBlank() } ?: return null
            return CalendarNotificationEntry(
                key = key,
                mediaType = value.optString("media_type", "episode")
                    .ifBlank { "episode" },
                title = title,
                subtitle = value.optString("subtitle"),
                releaseDate = releaseDate,
                exactAt = value.longOrNull("exact_at"),
                exactSource = value.stringOrNull("exact_source"),
                tmdbId = value.longOrNull("tmdb_id"),
                showTmdbId = value.longOrNull("show_tmdb_id"),
                showTvdbId = value.longOrNull("show_tvdb_id"),
                seasonNumber = value.intOrNull("season_number"),
                episodeNumber = value.intOrNull("episode_number"),
                posterPath = value.stringOrNull("poster_path"),
                origin = value.optString("origin", CalendarNotificationStore.ORIGIN_SERVER),
                updatedAt = value.optLong("updated_at", System.currentTimeMillis()),
                firedAt = value.longOrNull("fired_at"),
            )
        }

        /** Converts a Flutter StandardMessageCodec map into an app-origin row. */
        fun fromDart(value: Map<*, *>): CalendarNotificationEntry? {
            val key = value.string("key") ?: return null
            val releaseDate = value.string("release_date")?.take(10) ?: return null
            val title = value.string("title")?.takeIf { it.isNotBlank() } ?: return null
            val mediaType = value.string("media_type")
                ?.takeIf { it == "movie" || it == "episode" } ?: "episode"
            val exactAt = CalendarTime.parseIsoMillis(value.string("exact_at"))
            return CalendarNotificationEntry(
                key = key,
                mediaType = mediaType,
                title = title,
                subtitle = value.string("subtitle") ?: "",
                releaseDate = releaseDate,
                exactAt = exactAt,
                exactSource = if (exactAt == null) null else "server",
                tmdbId = value.long("tmdb_id"),
                showTmdbId = value.long("show_tmdb_id"),
                showTvdbId = value.long("show_tvdb_id"),
                seasonNumber = value.int("season_number"),
                episodeNumber = value.int("episode_number"),
                posterPath = value.string("poster_path"),
                origin = CalendarNotificationStore.ORIGIN_APP,
                updatedAt = System.currentTimeMillis(),
            )
        }
    }
}

private fun JSONObject.longOrNull(key: String): Long? =
    if (!has(key) || isNull(key)) null else optLong(key)

private fun JSONObject.intOrNull(key: String): Int? =
    if (!has(key) || isNull(key)) null else optInt(key)

private fun JSONObject.stringOrNull(key: String): String? =
    if (!has(key) || isNull(key)) null else optString(key).takeIf { it.isNotBlank() }

private fun Map<*, *>.string(key: String): String? =
    this[key]?.toString()?.takeIf { it.isNotBlank() }

private fun Map<*, *>.long(key: String): Long? = when (val value = this[key]) {
    null -> null
    is Number -> value.toLong()
    is String -> value.toLongOrNull()
    else -> null
}

private fun Map<*, *>.int(key: String): Int? = when (val value = this[key]) {
    null -> null
    is Number -> value.toInt()
    is String -> value.toIntOrNull()
    else -> null
}
