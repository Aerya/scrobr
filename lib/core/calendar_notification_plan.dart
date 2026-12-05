import '../l10n/strings.dart';
import 'format.dart';

/// Minutes after local midnight used when Scrob only gives a release date.
/// 09:00 keeps date-only releases away from midnight while still landing on
/// the day the user sees in the calendar.
const defaultCalendarNotificationMinutes = 9 * 60;

/// How far ahead release alarms are scheduled in one pass. The background
/// worker refreshes every six hours, so a short horizon keeps the number of
/// exact alarms bounded without missing anything.
const calendarNotificationHorizonDays = 14;

/// One calendar row, reduced to everything a notification needs.
class CalendarNotificationPlanEntry {
  const CalendarNotificationPlanEntry({
    required this.key,
    required this.mediaType,
    required this.title,
    required this.subtitle,
    required this.releaseDate,
    this.exactAt,
    this.tmdbId,
    this.showTmdbId,
    this.showTvdbId,
    this.seasonNumber,
    this.episodeNumber,
    this.posterPath,
  });

  final String key;
  final String mediaType;
  final String title;
  final String subtitle;
  final String releaseDate;

  /// A real instant from the server (`air_date` with a clock time), or from a
  /// source such as TVmaze. Null means the release is only known by date.
  final DateTime? exactAt;
  final int? tmdbId;
  final int? showTmdbId;
  final int? showTvdbId;
  final int? seasonNumber;
  final int? episodeNumber;
  final String? posterPath;

  bool get isMovie => mediaType == 'movie';

  /// The moment an alarm should fire. Exact timestamps win; otherwise the
  /// release date plus [fallbackMinutes] in the user's configured Scrobr time
  /// zone (or the phone zone when no override is set).
  DateTime effectiveAt(
    int fallbackMinutes, {
    DateTime Function(String releaseDate, int minutes)? fallbackBuilder,
  }) {
    final exact = exactAt;
    if (exact != null) return exact.toLocal();
    final builder = fallbackBuilder ?? _fallbackInstant;
    return builder(releaseDate, fallbackMinutes) ??
        DateTime.fromMillisecondsSinceEpoch(0);
  }

  Map<String, dynamic> toPayload() => {
    'key': key,
    'media_type': mediaType,
    'title': title,
    'subtitle': subtitle,
    'release_date': releaseDate,
    'exact_at': exactAt?.toUtc().toIso8601String(),
    'tmdb_id': tmdbId,
    'show_tmdb_id': showTmdbId,
    'show_tvdb_id': showTvdbId,
    'season_number': seasonNumber,
    'episode_number': episodeNumber,
    'poster_path': posterPath,
  };
}

/// Stable identity shared by the app sync, the background calendar refresh and
/// the native scheduler. A delayed episode keeps its key, so its new date
/// replaces the old one instead of creating a second notification.
String calendarEntryKeyFor(Map<String, dynamic> entry) {
  final mediaType = calendarEntryMediaType(entry);
  final title = (entry.s('show_title') ?? entry.s('title') ?? '').trim();
  if (mediaType == 'movie') {
    final tmdbId = entry.i('tmdb_id');
    return 'movie:${tmdbId ?? _slug(title)}';
  }
  final showId = entry.i('show_tmdb_id') ?? entry.i('show_tvdb_id');
  final season = entry.i('season_number');
  final episode = entry.i('episode_number');
  if (showId != null && season != null && episode != null) {
    return 'episode:$showId:$season:$episode';
  }
  final date = _firstTen(entry.s('air_date') ?? entry.s('release_date'));
  return 'episode:${_slug(title)}:$date:$season:$episode';
}

String calendarEntryMediaType(Map<String, dynamic> entry) {
  final explicit = entry.s('media_type');
  if (explicit == 'movie' || explicit == 'episode') return explicit!;
  // Server calendar rows omit media_type. Episodes carry a show and season;
  // movie rows are the only ones with a bare tmdb_id and a title.
  if (entry.i('show_tmdb_id') != null ||
      entry.i('show_tvdb_id') != null ||
      entry.i('season_number') != null ||
      entry.i('episode_number') != null) {
    return 'episode';
  }
  return 'movie';
}

String _firstTen(String? value) {
  if (value == null) return '';
  final text = value.trim();
  return text.length <= 10 ? text : text.substring(0, 10);
}

String _slug(String value) {
  final normalized = value
      .toLowerCase()
      .replaceAll(RegExp(r'[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-+|-+$'), '');
  if (normalized.isEmpty) return 'unknown';
  return normalized.length <= 80 ? normalized : normalized.substring(0, 80);
}

/// Parses a full timestamp. Date-only values return null on purpose: they are
/// calendar dates, not instants, and converting them through a time zone can
/// move them to the previous or next day.
DateTime? parseCalendarNotificationInstant(String? value) {
  if (value == null) return null;
  final text = value.trim();
  if (text.length <= 10) return null;
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  final hasZone =
      text.endsWith('Z') || RegExp(r'[+-]\d{2}:?\d{2}$').hasMatch(text);
  if (!hasZone) {
    // Scrob serializes UTC without a trailing Z.
    return DateTime.utc(
      parsed.year,
      parsed.month,
      parsed.day,
      parsed.hour,
      parsed.minute,
      parsed.second,
      parsed.millisecond,
      parsed.microsecond,
    );
  }
  return parsed.toUtc();
}

/// Builds a plan entry from one calendar row, or null when the row has no
/// usable release date.
CalendarNotificationPlanEntry? calendarNotificationEntryFor(
  Map<String, dynamic> raw,
) {
  final rawDate = raw.s('air_date') ?? raw.s('release_date');
  final releaseDate = _releaseDate(rawDate);
  if (releaseDate == null) return null;

  final mediaType = calendarEntryMediaType(raw);
  final season = raw.i('season_number');
  final episode = raw.i('episode_number');
  final episodeName = (raw.s('episode_name') ?? raw.s('name') ?? '').trim();

  final title =
      (mediaType == 'movie'
          ? (raw.s('title') ?? raw.s('show_title'))
          : (raw.s('show_title') ?? raw.s('title'))) ??
      '';
  if (title.trim().isEmpty) return null;

  final subtitle = mediaType == 'movie'
      ? tr("Movie release")
      : _episodeSubtitle(season, episode, episodeName);

  final exactAt =
      parseCalendarNotificationInstant(raw.s('exact_at')) ??
      parseCalendarNotificationInstant(rawDate);

  return CalendarNotificationPlanEntry(
    key: calendarEntryKeyFor(raw),
    mediaType: mediaType,
    title: title.trim(),
    subtitle: subtitle,
    releaseDate: releaseDate,
    exactAt: exactAt,
    tmdbId: raw.i('tmdb_id'),
    showTmdbId: raw.i('show_tmdb_id'),
    showTvdbId: raw.i('show_tvdb_id'),
    seasonNumber: season,
    episodeNumber: episode,
    posterPath: raw.s('poster_path'),
  );
}

String _episodeSubtitle(int? season, int? episode, String name) {
  final code = (season != null && episode != null)
      ? 'S${season.toString().padLeft(2, '0')}E${episode.toString().padLeft(2, '0')}'
      : '';
  if (code.isNotEmpty && name.isNotEmpty) return '$code · $name';
  if (code.isNotEmpty) return code;
  if (name.isNotEmpty) return name;
  return tr("New episode");
}

String? _releaseDate(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final text = raw.trim();
  if (RegExp(r'^\d{4}-\d{2}-\d{2}').hasMatch(text))
    return text.substring(0, 10);
  final parsed = DateTime.tryParse(text);
  if (parsed == null) return null;
  return '${parsed.year.toString().padLeft(4, '0')}-'
      '${parsed.month.toString().padLeft(2, '0')}-'
      '${parsed.day.toString().padLeft(2, '0')}';
}

DateTime? _fallbackInstant(String releaseDate, int minutes) {
  final parsed = DateTime.tryParse(releaseDate);
  if (parsed == null) return null;
  final safeMinutes = minutes.clamp(0, 24 * 60 - 1);
  return DateTime(
    parsed.year,
    parsed.month,
    parsed.day,
    safeMinutes ~/ 60,
    safeMinutes % 60,
  );
}

/// Merges the server calendar with the followed-titles rows the server omits.
/// Server rows win because they carry the live watched/collected flags.
List<Map<String, dynamic>> mergeCalendarNotificationSources({
  required List<Map<String, dynamic>> server,
  required List<Map<String, dynamic>> followed,
}) {
  final merged = <Map<String, dynamic>>[];
  final seen = <String>{};
  for (final raw in server) {
    final entry = <String, dynamic>{
      ...raw,
      'media_type': calendarEntryMediaType(raw),
    };
    if (seen.add(calendarEntryKeyFor(entry))) merged.add(entry);
  }
  for (final raw in followed) {
    final entry = <String, dynamic>{
      ...raw,
      'media_type': calendarEntryMediaType(raw),
    };
    if (seen.add(calendarEntryKeyFor(entry))) merged.add(entry);
  }
  return merged;
}

/// Entries that should have an alarm right now, one per stable key.
List<CalendarNotificationPlanEntry> upcomingCalendarNotificationEntries(
  Iterable<Map<String, dynamic>> entries, {
  required DateTime now,
  int fallbackMinutes = defaultCalendarNotificationMinutes,
  int horizonDays = calendarNotificationHorizonDays,
  DateTime Function(String releaseDate, int minutes)? fallbackBuilder,
}) {
  // Include the whole final calendar day, not just the same clock time.
  final horizon = DateTime(
    now.year,
    now.month,
    now.day + horizonDays,
    23,
    59,
    59,
    999,
  );
  final today = dateString(now);
  final best = <String, CalendarNotificationPlanEntry>{};

  for (final raw in entries) {
    final entry = calendarNotificationEntryFor(raw);
    if (entry == null) continue;
    final at = entry.effectiveAt(
      fallbackMinutes,
      fallbackBuilder: fallbackBuilder,
    );
    final future = at.isAfter(now);
    // A date-only release whose 09:00 slot already passed today is still
    // worth one catch-up alert when the app is first opened (or the feature
    // was just enabled). Exact timestamps in the past are left alone.
    final catchUpToday = entry.exactAt == null && entry.releaseDate == today;
    if ((!future && !catchUpToday) || at.isAfter(horizon)) continue;
    final previous = best[entry.key];
    if (previous == null || _score(entry) > _score(previous)) {
      best[entry.key] = entry;
    }
  }

  final planned = best.values.toList()
    ..sort(
      (a, b) => a
          .effectiveAt(fallbackMinutes, fallbackBuilder: fallbackBuilder)
          .compareTo(
            b.effectiveAt(fallbackMinutes, fallbackBuilder: fallbackBuilder),
          ),
    );
  return planned;
}

/// `yyyy-MM-dd` in the supplied zone-aware clock.
String dateString(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';

int _score(CalendarNotificationPlanEntry entry) {
  var score = 0;
  if (entry.exactAt != null) score += 4;
  if ((entry.posterPath ?? '').isNotEmpty) score += 2;
  if (entry.showTmdbId != null || entry.showTvdbId != null) score += 1;
  if (entry.seasonNumber != null && entry.episodeNumber != null) score += 1;
  return score;
}

/// `00:00` style label for a minute-of-day preference.
String formatCalendarNotificationTime(int minutes) {
  final safe = minutes.clamp(0, 24 * 60 - 1);
  final hour = (safe ~/ 60).toString().padLeft(2, '0');
  final minute = (safe % 60).toString().padLeft(2, '0');
  return '$hour:$minute';
}
