import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/calendar_notification_plan.dart';

Map<String, dynamic> _episode({
  String date = '2026-12-05',
  int season = 1,
  int episode = 2,
  String name = 'The Test',
}) =>
    {
      'media_type': 'episode',
      'air_date': date,
      'show_tmdb_id': 100,
      'show_title': 'Test Show',
      'season_number': season,
      'episode_number': episode,
      'episode_name': name,
    };

void main() {
  group('calendar entry identity', () {
    test('episode keys use show, season and episode', () {
      expect(
        calendarEntryKeyFor(_episode()),
        'episode:100:1:2',
      );
    });

    test('server rows without media_type are classified by shape', () {
      final raw = _episode()..remove('media_type');
      expect(calendarEntryMediaType(raw), 'episode');
      expect(calendarEntryKeyFor(raw), 'episode:100:1:2');
      expect(
        calendarEntryMediaType({'tmdb_id': 7, 'title': 'A Movie'}),
        'movie',
      );
      expect(
        calendarEntryKeyFor({'tmdb_id': 7, 'title': 'A Movie'}),
        'movie:7',
      );
    });

    test('a delayed episode keeps its key so the date can be replaced', () {
      expect(
        calendarEntryKeyFor(_episode(date: '2026-12-05')),
        calendarEntryKeyFor(_episode(date: '2026-12-12')),
      );
    });

    test('title fallback is stable when ids are missing', () {
      final entry = {
        'air_date': '2026-12-05',
        'show_title': 'Test Show',
        'season_number': 2,
        'episode_number': 3,
      };
      expect(calendarEntryKeyFor(entry), 'episode:test-show:2026-12-05:2:3');
    });
  });

  group('calendar notification entries', () {
    test('an episode gets a padded subtitle', () {
      final entry = calendarNotificationEntryFor(_episode())!;
      expect(entry.mediaType, 'episode');
      expect(entry.title, 'Test Show');
      expect(entry.subtitle, 'S01E02 · The Test');
      expect(entry.releaseDate, '2026-12-05');
      expect(entry.effectiveAt(9 * 60), DateTime(2026, 12, 5, 9, 0));
    });

    test('a movie gets a movie subtitle', () {
      final entry = calendarNotificationEntryFor({
        'media_type': 'movie',
        'release_date': '2026-12-06',
        'tmdb_id': 42,
        'title': 'A Movie',
      })!;
      expect(entry.mediaType, 'movie');
      expect(entry.subtitle, 'Movie release');
      expect(entry.effectiveAt(9 * 60), DateTime(2026, 12, 6, 9, 0));
    });

    test('an exact timestamp wins over the date fallback', () {
      final entry = calendarNotificationEntryFor({
        ..._episode(),
        'exact_at': '2026-12-05T20:30:00Z',
      })!;
      expect(entry.exactAt, DateTime.utc(2026, 12, 5, 20, 30));
      expect(
        entry.effectiveAt(9 * 60).toUtc(),
        DateTime.utc(2026, 12, 5, 20, 30),
      );
    });

    test('rows with no usable date are ignored', () {
      expect(calendarNotificationEntryFor(_episode(date: 'unknown')), isNull);
      expect(
        calendarNotificationEntryFor(_episode()..remove('air_date')),
        isNull,
      );
    });
  });

  group('instant parsing', () {
    test('date-only values are not treated as instants', () {
      expect(parseCalendarNotificationInstant('2026-12-05'), isNull);
      expect(parseCalendarNotificationInstant(''), isNull);
      expect(parseCalendarNotificationInstant(null), isNull);
    });

    test('UTC and offset timestamps become the same instant', () {
      expect(
        parseCalendarNotificationInstant('2026-12-05T20:30:00Z'),
        DateTime.utc(2026, 12, 5, 20, 30),
      );
      expect(
        parseCalendarNotificationInstant('2026-12-06T02:00:00+05:30'),
        DateTime.utc(2026, 12, 5, 20, 30),
      );
    });

    test('naive Scrob timestamps are treated as UTC', () {
      expect(
        parseCalendarNotificationInstant('2026-12-05T20:30:00'),
        DateTime.utc(2026, 12, 5, 20, 30),
      );
    });
  });

  group('upcoming plan', () {
    test('only future entries within the horizon are scheduled', () {
      final now = DateTime(2026, 12, 3, 8, 0);
      final planned = upcomingCalendarNotificationEntries(
        [
          _episode(date: '2026-12-03', season: 1, episode: 1),
          _episode(date: '2026-12-05', season: 1, episode: 2),
          _episode(date: '2026-11-30', season: 1, episode: 3),
          _episode(date: '2026-12-30', season: 1, episode: 4),
        ],
        now: now,
        fallbackMinutes: 9 * 60,
      );
      expect(planned.map((entry) => entry.key), [
        'episode:100:1:1',
        'episode:100:1:2',
      ]);
    });

    test('a date-only release later today is caught up after 09:00', () {
      final now = DateTime(2026, 12, 3, 10, 0);
      final planned = upcomingCalendarNotificationEntries(
        [_episode(date: '2026-12-03')],
        now: now,
        fallbackMinutes: 9 * 60,
      );
      expect(planned, hasLength(1));
      expect(planned.first.effectiveAt(9 * 60), DateTime(2026, 12, 3, 9, 0));
    });

    test('an exact timestamp in the past is not caught up', () {
      final now = DateTime(2026, 12, 3, 10, 0);
      final planned = upcomingCalendarNotificationEntries(
        [
          {
            ..._episode(date: '2026-12-03'),
            'exact_at': '2026-12-02T00:00:00Z',
          },
        ],
        now: now,
        fallbackMinutes: 9 * 60,
      );
      expect(planned, isEmpty);
    });

    test('duplicate rows keep the richer one', () {
      final now = DateTime(2026, 12, 3, 8, 0);
      final planned = upcomingCalendarNotificationEntries(
        [
          _episode(date: '2026-12-05'),
          {
            ..._episode(date: '2026-12-05'),
            'poster_path': '/poster.jpg',
            'show_tvdb_id': 55,
          },
        ],
        now: now,
      );
      expect(planned, hasLength(1));
      expect(planned.first.showTvdbId, 55);
    });

    test('the 14-day horizon is inclusive of the release date', () {
      final now = DateTime(2026, 12, 3, 8, 0);
      final planned = upcomingCalendarNotificationEntries(
        [
          _episode(date: '2026-12-17'),
          _episode(date: '2026-12-18'),
        ],
        now: now,
      );
      expect(planned.map((entry) => entry.releaseDate), ['2026-12-17']);
    });
  });

  group('merging sources', () {
    test('server rows win and followed rows fill gaps', () {
      final merged = mergeCalendarNotificationSources(
        server: [
          _episode(date: '2026-12-05', season: 1, episode: 1),
        ],
        followed: [
          _episode(date: '2026-12-05', season: 1, episode: 1),
          _episode(date: '2026-12-06', season: 1, episode: 2),
          {
            'media_type': 'movie',
            'air_date': '2026-12-07',
            'tmdb_id': 9,
            'title': 'Followed Movie',
          },
        ],
      );
      expect(merged, hasLength(3));
      expect(merged.first['media_type'], 'episode');
      expect(merged.last['media_type'], 'movie');
    });

    test('server rows without media_type are marked explicitly', () {
      final merged = mergeCalendarNotificationSources(
        server: [_episode()..remove('media_type')],
        followed: const [],
      );
      expect(merged.single['media_type'], 'episode');
    });
  });

  test('time labels are 24-hour zero padded', () {
    expect(formatCalendarNotificationTime(0), '00:00');
    expect(formatCalendarNotificationTime(9 * 60), '09:00');
    expect(formatCalendarNotificationTime(23 * 60 + 5), '23:05');
    expect(dateString(DateTime(2026, 1, 2)), '2026-01-02');
  });
}
