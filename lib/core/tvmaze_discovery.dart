import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';
import 'allo_typography.dart';
import 'app_state.dart';
import 'format.dart';
import 'nav.dart';

/// TVmaze-backed Asian drama discovery.
///
/// TVmaze has no TMDB ids, so cards render from the TVmaze poster immediately
/// and only resolve a TMDB id when the user taps one. The lookup is cached, so
/// only the first tap on a new title pays for it.
class TvmazeDiscovery {
  TvmazeDiscovery(this.app);

  final AppState app;

  static const _cacheKey = 'scrobr_tvmaze_discovery_cache';
  static const _mapKey = 'scrobr_tvmaze_tmdb_map';
  static const _cacheTtl = Duration(minutes: 30);
  static const _mapTtl = Duration(days: 30);
  static const _dayOffsets = [0, 1];

  Future<List<Map<String, dynamic>>> load() async {
    final prefs = await SharedPreferences.getInstance();
    final today = _dateString(DateTime.now());
    final cached = _readCache(prefs, today);
    if (cached != null) return cached;

    final results = await Future.wait([
      for (final offset in _dayOffsets)
        for (final country in const ['KR', 'CN', 'JP'])
          _schedule(offset, country),
    ]);
    final seen = <int>{};
    final shows = <Map<String, dynamic>>[];
    for (final episodes in results) {
      for (final episode in episodes) {
        final show = asMap(episode['show']);
        final id = show.i('id');
        if (id == null || !seen.add(id)) continue;
        final genres = (show['genres'] as List? ?? const [])
            .map((value) => '$value')
            .toSet();
        if (!genres.contains('Drama') ||
            genres.contains('Animation') ||
            genres.contains('Anime')) {
          continue;
        }
        if (!const {
          'Korean',
          'Chinese',
          'Japanese',
        }.contains(show.s('language'))) {
          continue;
        }
        shows.add(_item(show));
      }
    }
    shows.sort((a, b) => _weight(b).compareTo(_weight(a)));
    final items = shows.take(20).toList();
    await prefs.setString(
      _cacheKey,
      jsonEncode({
        'date': today,
        'saved_at': DateTime.now().toIso8601String(),
        'items': items,
      }),
    );
    return items;
  }

  Future<List<Map<String, dynamic>>> _schedule(
    int offset,
    String country,
  ) async {
    final day = _dateString(DateTime.now().add(Duration(days: offset)));
    final uri = Uri.https('api.tvmaze.com', '/schedule', {
      'date': day,
      'country': country,
    });
    try {
      final response = await http
          .get(uri, headers: {'Accept': 'application/json'})
          .timeout(const Duration(seconds: 12));
      if (response.statusCode != 200) return const [];
      final decoded = jsonDecode(response.body);
      return decoded is List ? asMaps(decoded) : const [];
    } catch (_) {
      return const [];
    }
  }

  Map<String, dynamic> _item(Map<String, dynamic> show) {
    final image = asMap(show['image']);
    final rating = asMap(show['rating']);
    final externals = asMap(show['externals']);
    return {
      'tmdb_id': null,
      'tvmaze_id': show.i('id'),
      'imdb_id': externals.s('imdb'),
      'type': 'series',
      'title': show.s('name'),
      'poster_path': image.s('medium'),
      'release_date': show.s('premiered'),
      'tmdb_rating': rating.d('average'),
      'weight': show.d('weight'),
    };
  }

  double _weight(Map<String, dynamic> item) {
    return item.d('weight') ?? item.d('tmdb_rating') ?? 0;
  }

  List<Map<String, dynamic>>? _readCache(
    SharedPreferences prefs,
    String today,
  ) {
    final raw = prefs.getString(_cacheKey);
    if (raw == null) return null;
    try {
      final data = asMap(jsonDecode(raw));
      if (data.s('date') != today) return null;
      final saved = DateTime.tryParse(data.s('saved_at') ?? '');
      if (saved == null || DateTime.now().difference(saved) > _cacheTtl) {
        return null;
      }
      return asMaps(data['items']);
    } catch (_) {
      return null;
    }
  }

  Map<String, int> _readMap(SharedPreferences prefs) {
    final raw = prefs.getString(_mapKey);
    if (raw == null) return {};
    try {
      final data = asMap(jsonDecode(raw));
      final saved = DateTime.tryParse(data.s('saved_at') ?? '');
      if (saved == null || DateTime.now().difference(saved) > _mapTtl) {
        return {};
      }
      final ids = asMap(data['ids']);
      final result = <String, int>{};
      for (final key in ids.keys) {
        final id = ids.i(key);
        if (id != null) result[key] = id;
      }
      return result;
    } catch (_) {
      return {};
    }
  }

  Future<void> _writeMap(SharedPreferences prefs, Map<String, int> ids) async {
    await prefs.setString(
      _mapKey,
      jsonEncode({'saved_at': DateTime.now().toIso8601String(), 'ids': ids}),
    );
  }

  /// Opens a TVmaze card, resolving its TMDB id on demand.
  Future<void> open(BuildContext context, Map<String, dynamic> item) async {
    final existing = item.i('tmdb_id');
    if (existing != null) {
      openMedia(context, item);
      return;
    }
    final messenger = ScaffoldMessenger.maybeOf(context);
    messenger?.showSnackBar(
      SnackBar(content: Text(tr("Finding this title on TMDB…"))),
    );
    final resolved = await _resolve(item);
    messenger?.hideCurrentSnackBar();
    if (!context.mounted) return;
    if (resolved == null) {
      messenger?.showSnackBar(
        SnackBar(content: Text(tr("No TMDB match found for this title"))),
      );
      return;
    }
    openMedia(context, resolved);
  }

  Future<Map<String, dynamic>?> _resolve(Map<String, dynamic> item) async {
    final prefs = await SharedPreferences.getInstance();
    final tvmazeId = item.i('tvmaze_id');
    final ids = _readMap(prefs);
    final cached = tvmazeId == null ? null : ids['$tvmazeId'];
    if (cached != null) return {...item, 'tmdb_id': cached};

    final imdb = item.s('imdb_id');
    Map<String, dynamic>? hit;
    if (imdb != null && imdb.startsWith('tt')) {
      try {
        hit = _firstTmdb(
          await app.get('/media/find-by-imdb', {'imdb_id': imdb}),
          title: item.s('title'),
        );
      } catch (_) {
        hit = null;
      }
    }
    if (hit == null) {
      try {
        hit = _firstTmdb(
          await app.get('/media/search', {
            'q': item.s('title') ?? '',
            'type': 'series',
          }),
          title: item.s('title'),
        );
      } catch (_) {
        hit = null;
      }
    }
    if (hit == null) return null;
    final id = hit.i('tmdb_id');
    if (id == null) return null;
    if (tvmazeId != null) {
      ids['$tvmazeId'] = id;
      await _writeMap(prefs, ids);
    }
    return {
      ...item,
      ...hit,
      'type': 'series',
      'title': item.s('title') ?? hit.s('title'),
      'poster_path': hit.s('poster_path') ?? item.s('poster_path'),
    };
  }

  Map<String, dynamic>? _firstTmdb(dynamic raw, {String? title}) {
    Map<String, dynamic>? first;
    final wanted = (title ?? '').trim().toLowerCase();
    for (final item in asMaps(raw)) {
      if (item.i('tmdb_id') == null && item.i('id') == null) continue;
      first ??= item;
      if (wanted.isNotEmpty &&
          (item.s('title') ?? '').trim().toLowerCase() == wanted) {
        return item;
      }
    }
    return first;
  }
}

String _dateString(DateTime value) =>
    '${value.year.toString().padLeft(4, '0')}-'
    '${value.month.toString().padLeft(2, '0')}-'
    '${value.day.toString().padLeft(2, '0')}';
