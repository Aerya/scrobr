import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/app_state.dart';
import '../core/timing.dart';
import '../core/format.dart';
import '../core/nav.dart';
import '../widgets/swipe_pages.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import 'browse_screen.dart';
import '../core/friendly_error.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  String _type = 'movie';
  final Map<String, Future<_DiscoverData>> _futures = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _futures.putIfAbsent(_type, () => _load(_type));
    // Warm the other tab so switching Movies/Shows is instant, not a skeleton.
    final other = _type == 'movie' ? 'series' : 'movie';
    _futures.putIfAbsent(other, () => _load(other));
  }

  Future<_DiscoverData> _load(String type) async {
    final app = ScrobScope.read(context);
    final isMovie = type == 'movie';
    const ttl = discoverCacheTtl;
    final results = await Future.wait([
      app.tryGet(
        isMovie ? '/media/trending/movies' : '/media/trending/shows',
        null,
        ttl,
      ),
      app.tryGet(
        isMovie ? '/media/now-playing' : '/media/on-air-this-week',
        null,
        ttl,
      ),
      app.tryGet(
        isMovie ? '/media/upcoming' : '/media/new-episodes',
        null,
        ttl,
      ),
      app.tryGet(
        isMovie ? '/media/top-rated-movies' : '/media/top-rated-shows',
        null,
        ttl,
      ),
      app.tryGet('/media/hidden-gems', {'type': type}, ttl),
      app.tryGet('/media/for-you', null, ttl),
      app.tryGet('/media/streaming', {'type': type}, ttl),
      app.tryGet('/media/trending/trailers', null, ttl),
      if (!isMovie)
        app.tryGet('/media/tmdb/list', {
          'type': 'series',
          'category': 'popular',
          'genre': ['Drama'],
          'original_language': 'ko',
          'status': 'Returning Series',
          'page': 1,
        }, ttl),
      if (!isMovie) _loadTrendingAsianDramas(app),
    ]);
    if (results.every((result) => result == null)) {
      throw Exception('Could not load discovery');
    }
    return _DiscoverData(
      trending: asMaps(asMap(results[0])['results']),
      nowPlaying: asMaps(asMap(results[1])['results']),
      upcoming: asMaps(asMap(results[2])['results']),
      topRated: asMaps(asMap(results[3])['results']),
      hiddenGems: asMaps(asMap(results[4])['results']),
      forYou: asMaps(asMap(results[5])['results']),
      streaming: asMaps(asMap(results[6])['results']),
      trailers: asMaps(asMap(results[7])['results']),
      kdramas: isMovie ? const [] : asMaps(asMap(results[8])['results']),
      trendingAsian: isMovie
          ? const []
          : (results[9] as List<Map<String, dynamic>>),
    );
  }

  /// Currently airing Korean/Chinese/Japanese dramas.
  ///
  /// The server's `trending` category is a single global TMDB page that is
  /// language-filtered afterwards, so it returned long-running franchises
  /// (Kamen Rider 1971) and anime. Instead ask for `popular` per language,
  /// restricted to shows that premiered this/last year and are still
  /// "Returning Series" (what TMDB calls a show that is on air). Titles that
  /// also appear in the global on-air feeds are ranked first, then the rest
  /// are interleaved ko/zh/ja so one country cannot fill the row.
  Future<List<Map<String, dynamic>>> _loadTrendingAsianDramas(
    AppState app,
  ) async {
    final year = DateTime.now().year;
    const ttl = discoverCacheTtl;
    const languages = ['ko', 'zh', 'ja'];
    final years = [year, year - 1];
    final lists = await Future.wait([
      for (final language in languages)
        for (final y in years)
          app.tryGet('/media/tmdb/list', {
            'type': 'series',
            'category': 'popular',
            'genre': ['Drama'],
            'original_language': language,
            'year': [y],
            'status': 'Returning Series',
            'page': 1,
          }, ttl),
    ]);
    final airing = await Future.wait([
      app.tryGet('/media/on-air-today', {'page': 1}, ttl),
      app.tryGet('/media/on-air-today', {'page': 2}, ttl),
      app.tryGet('/media/on-air-this-week', null, ttl),
    ]);
    final airingIds = <int>{};
    for (final raw in airing) {
      for (final item in asMaps(asMap(raw)['results'])) {
        final id = item.i('tmdb_id');
        if (id != null) airingIds.add(id);
      }
    }
    // One queue per language, this-year first (lists are ordered ko:y,y-1,...).
    final queues = <List<Map<String, dynamic>>>[];
    final seen = <int>{};
    for (var l = 0; l < languages.length; l++) {
      final queue = <Map<String, dynamic>>[];
      for (var k = 0; k < years.length; k++) {
        final raw = lists[l * years.length + k];
        for (final item in asMaps(asMap(raw)['results'])) {
          final id = item.i('tmdb_id');
          if (id != null && seen.add(id)) queue.add(item);
        }
      }
      queues.add(queue);
    }
    final matched = <Map<String, dynamic>>[];
    for (final queue in queues) {
      matched.addAll(queue.where((i) => airingIds.contains(i.i('tmdb_id'))));
      queue.removeWhere((i) => airingIds.contains(i.i('tmdb_id')));
    }
    final result = <Map<String, dynamic>>[...matched];
    var index = 0;
    while (result.length < 20 && queues.any((q) => index < q.length)) {
      for (final queue in queues) {
        if (index < queue.length && result.length < 20) {
          result.add(queue[index]);
        }
      }
      index++;
    }
    return result;
  }

  Future<void> _reload() async {
    final next = _load(_type);
    setState(() => _futures[_type] = next);
    await next;
  }

  void _setType(String value) {
    if (value == _type) return;
    setState(() {
      _type = value;
      _futures.putIfAbsent(value, () => _load(value));
    });
  }

  Future<void> _pick() async {
    final app = ScrobScope.read(context);
    try {
      final result = asMap(await app.get('/media/pick', {'type': _type}));
      if (!mounted) return;
      if (result.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Nothing to pick from yet')),
        );
        return;
      }
      openMedia(context, result);
    } on ApiException catch (e) {
      if (!e.message.contains('no_sources')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not pick: ${friendlyError(e)}')),
          );
        }
        return;
      }
      // The server only personalises picks when the user has a streaming
      // service or media-server source. Fall back to public trending titles
      // so the button still does something useful.
      try {
        final data = asMap(
          await app.get(
            _type == 'movie'
                ? '/media/trending/movies'
                : '/media/trending/shows',
          ),
        );
        final items = data.maps('results');
        if (items.isEmpty) {
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Add a source in Connections to get picks'),
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        openMedia(context, items[Random().nextInt(items.length)]);
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Picked from trending — add a source in Connections for personalised picks',
            ),
          ),
        );
      } catch (fallbackError) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text('Could not pick: $fallbackError')),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Could not pick: ${friendlyError(e)}')),
        );
      }
    }
  }

  Widget _buildPage(String type) {
    final future = _futures.putIfAbsent(type, () => _load(type));
    return FutureBuilder<_DiscoverData>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const DashboardSkeleton();
        }
        if (snapshot.hasError) {
          return ErrorView(
            message: friendlyError(snapshot.error),
            onRetry: _reload,
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return const EmptyState(title: 'Nothing to discover');
        }
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            key: PageStorageKey<String>('discover-$type'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              MediaRow(
                title: 'Trending ${type == 'movie' ? 'Movies' : 'Shows'}',
                items: data.trending,
                onSeeAll: () =>
                    pushScreen(context, BrowseScreen.trending(type: type)),
              ),
              MediaRow(
                title: 'Top Rated',
                items: data.topRated,
                onSeeAll: () =>
                    pushScreen(context, BrowseScreen.topRated(type: type)),
              ),
              MediaRow(
                title: type == 'movie' ? 'Now Playing' : 'On Air This Week',
                items: data.nowPlaying,
              ),
              MediaRow(
                title: type == 'movie' ? 'Upcoming' : 'New Episodes',
                items: data.upcoming,
              ),
              MediaRow(title: 'For You', items: data.forYou),
              if (type != 'movie') ...[
                MediaRow(
                  title: 'Trending Asian Dramas',
                  items: data.trendingAsian,
                ),
                MediaRow(title: 'Popular K-Dramas', items: data.kdramas),
              ],
              MediaRow(title: 'Hidden Gems', items: data.hiddenGems),
              MediaRow(title: 'On Your Services', items: data.streaming),
              if (type == 'movie') _TrailerRow(items: data.trailers),
              if (data.trending.isEmpty &&
                  data.nowPlaying.isEmpty &&
                  data.upcoming.isEmpty &&
                  data.topRated.isEmpty)
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: const Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Metadata is not available',
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        SizedBox(height: 4),
                        Text(
                          'An admin needs a TMDB key in the Scrob admin settings to power Discover.',
                          style: TextStyle(color: kMuted, fontSize: 12),
                        ),
                      ],
                    ),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Discover'),
        actions: [
          TextButton.icon(
            onPressed: () => openExplore(context, type: _type),
            icon: const Icon(Icons.grid_view_rounded, size: 18),
            label: const Text('Explore'),
          ),
          TextButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.casino_outlined, size: 18),
            label: const Text('Pick'),
          ),
          IconButton(
            tooltip: 'Search',
            onPressed: () => openSearch(context),
            icon: const Icon(Icons.search_rounded),
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
            child: SegmentedTabs<String>(
              segments: const [
                ButtonSegment(value: 'movie', label: Text('Movies')),
                ButtonSegment(value: 'series', label: Text('Shows')),
              ],
              selected: {_type},
              onSelectionChanged: (value) => _setType(value.first),
            ),
          ),
          Expanded(
            child: SwipePages(
              index: _type == 'movie' ? 0 : 1,
              onIndexChanged: (i) => _setType(i == 0 ? 'movie' : 'series'),
              itemCount: 2,
              itemBuilder: (context, i) =>
                  _buildPage(i == 0 ? 'movie' : 'series'),
            ),
          ),
        ],
      ),
    );
  }
}

class _DiscoverData {
  const _DiscoverData({
    required this.trending,
    required this.nowPlaying,
    required this.upcoming,
    required this.topRated,
    required this.hiddenGems,
    required this.forYou,
    required this.streaming,
    required this.trailers,
    required this.kdramas,
    required this.trendingAsian,
  });

  final List<Map<String, dynamic>> trending;
  final List<Map<String, dynamic>> nowPlaying;
  final List<Map<String, dynamic>> upcoming;
  final List<Map<String, dynamic>> topRated;
  final List<Map<String, dynamic>> hiddenGems;
  final List<Map<String, dynamic>> forYou;
  final List<Map<String, dynamic>> streaming;
  final List<Map<String, dynamic>> trailers;
  final List<Map<String, dynamic>> kdramas;
  final List<Map<String, dynamic>> trendingAsian;
}

class _TrailerRow extends StatelessWidget {
  const _TrailerRow({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: SectionHeader(title: 'Trending trailers'),
        ),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final url = ScrobScope.of(context)
                  .imageUrl(item.s('backdrop_path'), size: 'w300');
              return SizedBox(
                width: 210,
                child: InkWell(
                  borderRadius: BorderRadius.circular(10),
                  onTap: () async {
                    final key = item.s('trailer_key');
                    if (key == null) return;
                    await launchUrl(
                      Uri.parse('https://www.youtube.com/watch?v=$key'),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Stack(
                          fit: StackFit.expand,
                          children: [
                            Poster(url: url, radius: 8),
                            const Center(
                              child: Icon(
                                Icons.play_circle_fill_rounded,
                                size: 38,
                                color: Colors.white70,
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        item.s('title') ?? '',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}