import 'dart:math';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:url_launcher/url_launcher.dart';

import '../core/allo_typography.dart';
import '../core/api.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../core/timing.dart';
import '../core/tvmaze_discovery.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import '../widgets/swipe_pages.dart';
import 'browse_screen.dart';

class DiscoverScreen extends StatefulWidget {
  const DiscoverScreen({super.key});

  @override
  State<DiscoverScreen> createState() => _DiscoverScreenState();
}

class _DiscoverScreenState extends State<DiscoverScreen> {
  String _type = 'movie';
  bool _tvmazeDiscovery = false;
  Future<List<Map<String, dynamic>>>? _tvmazeFuture;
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
    ]);
    if (results.every((result) => result == null)) {
      throw Exception(tr("Could not load discovery"));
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
    );
  }

  Future<void> _reload() async {
    _tvmazeFuture = null;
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
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr("Nothing to pick from yet"))));
        return;
      }
      openMedia(context, result);
    } on ApiException catch (e) {
      if (!e.message.contains('no_sources')) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(tr("Could not pick: {0}", [friendlyError(e)])),
            ),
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
              SnackBar(
                content: Text(tr("Add a source in Connections to get picks")),
              ),
            );
          }
          return;
        }
        if (!mounted) return;
        openMedia(context, items[Random().nextInt(items.length)]);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr(
                "Picked from trending — add a source in Connections for personalised picks",
              ),
            ),
          ),
        );
      } catch (fallbackError) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(tr("Could not pick: {0}", [fallbackError]))),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not pick: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Widget _buildPage(String type) {
    final app = ScrobScope.of(context);
    if (_tvmazeDiscovery != app.tvmazeDiscovery) {
      _tvmazeDiscovery = app.tvmazeDiscovery;
      _tvmazeFuture = null;
      _futures.clear();
    }
    final asianFuture = app.tvmazeDiscovery && type != 'movie'
        ? (_tvmazeFuture ??= TvmazeDiscovery(app).load())
        : null;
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
          return EmptyState(title: tr("Nothing to discover"));
        }
        return RefreshIndicator(
          onRefresh: _reload,
          child: ListView(
            key: PageStorageKey<String>('discover-$type'),
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.only(bottom: 28),
            children: [
              MediaRow(
                title: tr("Trending {0}", [
                  type == 'movie' ? tr('Movies') : tr('Shows'),
                ]),
                items: data.trending,
                onSeeAll: () =>
                    pushScreen(context, BrowseScreen.trending(type: type)),
              ),
              MediaRow(
                title: tr("Top Rated"),
                items: data.topRated,
                onSeeAll: () =>
                    pushScreen(context, BrowseScreen.topRated(type: type)),
              ),
              MediaRow(
                title: type == 'movie'
                    ? tr("Now Playing")
                    : tr("On Air This Week"),
                items: data.nowPlaying,
              ),
              MediaRow(
                title: type == 'movie' ? tr("Upcoming") : tr("New Episodes"),
                items: data.upcoming,
              ),
              MediaRow(title: tr("For You"), items: data.forYou),
              if (type != 'movie' && asianFuture != null)
                FutureBuilder<List<Map<String, dynamic>>>(
                  future: asianFuture,
                  builder: (context, snapshot) => MediaRow(
                    title: tr("Trending Asian Dramas"),
                    items: snapshot.data ?? const [],
                    onItemTap: (item) =>
                        TvmazeDiscovery(app).open(context, item),
                  ),
                ),
              if (type != 'movie')
                MediaRow(title: tr("Popular K-Dramas"), items: data.kdramas),
              MediaRow(title: tr("Hidden Gems"), items: data.hiddenGems),
              MediaRow(title: tr("On Your Services"), items: data.streaming),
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
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tr("Metadata is not available"),
                          style: TextStyle(fontWeight: FontWeight.w700),
                        ),
                        SizedBox(height: 4),
                        Text(
                          tr(
                            "An admin needs a TMDB key in the Scrob admin settings to power Discover.",
                          ),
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
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Discover")),
        actions: [
          TextButton.icon(
            onPressed: () => openExplore(context, type: _type),
            icon: const Icon(Icons.grid_view_rounded, size: 18),
            label: Text(tr("Explore")),
          ),
          TextButton.icon(
            onPressed: _pick,
            icon: const Icon(Icons.casino_outlined, size: 18),
            label: Text(tr("Pick")),
          ),
          IconButton(
            tooltip: tr("Search"),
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
              segments: [
                ButtonSegment(value: 'movie', label: Text(tr("Movies"))),
                ButtonSegment(value: 'series', label: Text(tr("Shows"))),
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
}

class _TrailerRow extends StatelessWidget {
  const _TrailerRow({required this.items});

  final List<Map<String, dynamic>> items;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    if (items.isEmpty) return const SizedBox.shrink();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(16, 18, 16, 10),
          child: SectionHeader(title: tr("Trending trailers")),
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
