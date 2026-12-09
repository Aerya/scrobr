import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/app_time.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import '../widgets/swipe_pages.dart';

class HistoryScreen extends StatefulWidget {
  const HistoryScreen({super.key});

  @override
  State<HistoryScreen> createState() => _HistoryScreenState();
}

const _historyTypes = ['', 'movie', 'episode'];

/// Paged history for one tab. Each tab keeps its own list so adjacent tabs can
/// be shown side by side while swiping.
class _Feed {
  final events = <Map<String, dynamic>>[];
  final scroll = ScrollController();
  int page = 1;
  int totalPages = 1;
  bool loading = false;
  bool started = false;
  String? error;
}

class _HistoryScreenState extends State<HistoryScreen> {
  final _search = TextEditingController();
  final Map<String, _Feed> _feeds = {
    for (final type in _historyTypes) type: _Feed(),
  };
  int _seenRevision = -1;
  bool _searching = false;
  bool _initialised = false;
  bool _selecting = false;
  final Set<int> _selected = {};
  String _type = '';
  String _query = '';

  @override
  void initState() {
    super.initState();
    unawaited(_restoreType());
    for (final type in _historyTypes) {
      final feed = _feeds[type]!;
      feed.scroll.addListener(() {
        if (!feed.scroll.hasClients) return;
        final position = feed.scroll.position;
        if (position.pixels > position.maxScrollExtent - 500) {
          _load(type);
        }
      });
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = ScrobScope.of(context);
    if (!_initialised) {
      _initialised = true;
      _seenRevision = app.historyRevision;
    } else if (_seenRevision != app.historyRevision) {
      _seenRevision = app.historyRevision;
      _invalidateAll();
    }
  }

  @override
  void dispose() {
    _search.dispose();
    for (final feed in _feeds.values) {
      feed.scroll.dispose();
    }
    super.dispose();
  }

  /// Marks every tab stale. Tabs that are on screen (or kept alive next to it)
  /// reload themselves the next time they are built.
  void _invalidateAll() {
    setState(() {
      for (final feed in _feeds.values) {
        feed.started = false;
      }
    });
  }

  Future<void> _load(String type, {bool reset = false}) async {
    final feed = _feeds[type]!;
    if (feed.loading) return;
    if (!reset && feed.page > feed.totalPages) return;
    feed.started = true;
    setState(() {
      feed.loading = true;
      if (reset) {
        feed.page = 1;
        feed.totalPages = 1;
        feed.events.clear();
        feed.error = null;
      }
    });
    try {
      final data = asMap(
        await ScrobScope.of(context).get('/history', {
          'page': feed.page,
          'page_size': 30,
          if (type.isNotEmpty) 'type': type,
          if (_query.isNotEmpty) 'q': _query,
        }),
      );
      if (!mounted) return;
      setState(() {
        feed.events.addAll(data.maps('results'));
        feed.totalPages = data.i('total_pages') ?? 1;
        feed.page += 1;
      });
    } catch (e) {
      if (mounted) setState(() => feed.error = friendlyError(e));
    } finally {
      if (mounted) {
        setState(() => feed.loading = false);
        _fillIfShort(type);
      }
    }
  }

  /// Infinite scroll only fires when the user scrolls. Grouped rows can make a
  /// full page of 30 entries shorter than the screen, so nothing is scrollable
  /// and later pages (older movies, etc.) would never load. Keep fetching while
  /// the list is too short to scroll and more pages exist.
  void _fillIfShort(String type) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final feed = _feeds[type]!;
      if (feed.loading || feed.error != null || !feed.started) return;
      if (feed.page > feed.totalPages || !feed.scroll.hasClients) return;
      // Same threshold the scroll listener uses to ask for the next page.
      if (feed.scroll.position.maxScrollExtent < 500) _load(type);
    });
  }

  Future<void> _restoreType() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('scrobr_history_type');
    if (!mounted || saved == null || !_historyTypes.contains(saved)) return;
    setState(() => _type = saved);
  }

  void _setType(String value) {
    if (value == _type) return;
    setState(() => _type = value);
    unawaited(
      SharedPreferences.getInstance().then(
        (prefs) => prefs.setString('scrobr_history_type', value),
      ),
    );
  }

  void _reload() => _invalidateAll();

  Future<void> _deleteEvent(int id) async {
    try {
      await ScrobScope.of(context).delete('/history/event/$id');
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not delete entry: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    final app = ScrobScope.of(context);
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    var deleted = 0;
    for (final id in ids) {
      try {
        await app.delete('/history/event/$id');
        deleted++;
      } catch (_) {
        // Keep deleting the rest; report the partial count below.
      }
    }
    if (!mounted) return;
    _reload();
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted == ids.length
              ? tr("Deleted {0} entries", [deleted])
              : tr("Deleted {0} of {1} entries", [deleted, ids.length]),
        ),
      ),
    );
  }

  Future<void> _confirmUnwatch(Map<String, dynamic> media) async {
    final title = media.s('show_title') ?? media.s('title') ?? tr("this title");
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Unwatch title?")),
        content: Text(
          tr(
            "This removes \"{0}\" from your watched list. To remove just one viewing, use \"Delete entry\" instead.",
            [title],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Unwatch"), style: TextStyle(color: kDanger)),
          ),
        ],
      ),
    );
    if (ok == true) await _unwatch(media);
  }

  Future<void> _unwatch(Map<String, dynamic> media) async {
    final app = ScrobScope.of(context);
    try {
      await app.delete('/history/item', {
        if (media.i('id') != null) 'id': media.i('id'),
        'media_type': media.s('type'),
      });
      if (media.s('type') == 'movie') {
        final tmdb = media.i('tmdb_id');
        if (tmdb != null) app.noteMovieWatched(tmdb, false);
      }
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not unwatch: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: _searching
            ? TextField(
                controller: _search,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: tr("Search history"),
                  isDense: true,
                ),
                onSubmitted: (value) {
                  _query = value.trim();
                  _reload();
                },
              )
            : Text(tr("History")),
        actions: [
          IconButton(
            tooltip: _selecting ? tr("Cancel selection") : tr("Select history"),
            onPressed: () => setState(() {
              _selecting = !_selecting;
              if (!_selecting) _selected.clear();
            }),
            icon: Icon(
              _selecting ? Icons.close_rounded : Icons.checklist_rounded,
            ),
          ),
          IconButton(
            onPressed: () {
              setState(() => _searching = !_searching);
              if (!_searching) {
                _search.clear();
                _query = '';
                _reload();
              }
            },
            icon: Icon(_searching ? Icons.close_rounded : Icons.search_rounded),
          ),
        ],
      ),
      bottomNavigationBar: _selecting
          ? BottomAppBar(
              child: Row(
                children: [
                  Text(tr("{0} selected", [_selected.length])),
                  const Spacer(),
                  TextButton(
                    onPressed: _selected.isEmpty ? null : _deleteSelected,
                    child: Text(tr("Delete")),
                  ),
                ],
              ),
            )
          : null,
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: SegmentedTabs<String>(
              segments: [
                ButtonSegment(value: '', label: Text(tr("All"))),
                ButtonSegment(value: 'movie', label: Text(tr("Movies"))),
                ButtonSegment(value: 'episode', label: Text(tr("Episodes"))),
              ],
              selected: {_type},
              onSelectionChanged: (value) => _setType(value.first),
            ),
          ),
          Expanded(
            child: SwipePages(
              index: _historyTypes.indexOf(_type),
              onIndexChanged: (i) => _setType(_historyTypes[i]),
              itemCount: _historyTypes.length,
              itemBuilder: (context, i) => _buildList(_historyTypes[i]),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildList(String type) {
    final feed = _feeds[type]!;
    if (!feed.started && !feed.loading) {
      // First time this tab is built (or it was invalidated): fetch it.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted && !feed.started) _load(type, reset: true);
      });
    }
    if (feed.events.isEmpty && feed.loading) {
      return ListView(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        children: [
          for (var i = 0; i < 6; i++)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: SkeletonBox(height: 99, radius: 12),
            ),
        ],
      );
    }
    if (feed.events.isEmpty && feed.error != null) {
      return ListView(
        children: [
          ErrorView(
            message: feed.error!,
            onRetry: () => _load(type, reset: true),
          ),
        ],
      );
    }
    if (feed.events.isEmpty) {
      return ListView(
        children: [
          EmptyState(
            title: tr("No watch history yet"),
            body: tr("Mark something watched or connect a media server."),
          ),
        ],
      );
    }
    _fillIfShort(type);
    final now = AppTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String dateOf(Map<String, dynamic> event) {
      final watchedAt = AppTime.parse(event.s('watched_at'));
      if (watchedAt == null) return tr("Unknown date");
      final day = DateTime(watchedAt.year, watchedAt.month, watchedAt.day);
      if (day == today) return tr("Today");
      if (day == today.subtract(const Duration(days: 1)))
        return tr("Yesterday");
      return fmtDay(watchedAt);
    }

    // Episodes of one show logged back to back (a binge, or a bulk "mark
    // season") are folded into a single row instead of filling the screen.
    String? showKeyOf(Map<String, dynamic> event) {
      final media = asMap(event['media']);
      if (media.s('type') != 'episode') return null;
      final key = '${media.i('show_tmdb_id') ?? media.s('show_title') ?? ''}';
      return key.isEmpty ? null : key;
    }

    Widget tileFor(Map<String, dynamic> event, {bool compact = false}) {
      final id = event.i('id');
      return _HistoryTile(
        event: event,
        compact: compact,
        selectable: _selecting && id != null,
        selected: id != null && _selected.contains(id),
        onSelect: id == null
            ? null
            : () => setState(() {
                if (!_selected.add(id)) _selected.remove(id);
              }),
        onTap: () => openMedia(context, asMap(event['media'])),
        onDelete: () {
          final id = event.i('id');
          if (id != null) _deleteEvent(id);
        },
        onUnwatch: () => _confirmUnwatch(asMap(event['media'])),
      );
    }

    String? lastDate;
    final children = <Widget>[];
    final events = feed.events;
    var i = 0;
    while (i < events.length) {
      final event = events[i];
      final date = dateOf(event);
      if (date != lastDate) {
        children.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 6),
            child: Row(
              children: [
                if (date == tr("Today"))
                  Container(
                    width: 7,
                    height: 7,
                    margin: const EdgeInsets.only(right: 8),
                    decoration: BoxDecoration(
                      color: kAccent,
                      shape: BoxShape.circle,
                    ),
                  ),
                Text(
                  date.toUpperCase(),
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.2,
                    color: date == tr("Today") ? kAccentSoft : kMuted,
                  ),
                ),
                const SizedBox(width: 10),
                const Expanded(child: Divider()),
              ],
            ),
          ),
        );
        lastDate = date;
      }
      var end = i + 1;
      final key = showKeyOf(event);
      if (key != null) {
        while (end < events.length &&
            dateOf(events[end]) == date &&
            showKeyOf(events[end]) == key) {
          end++;
        }
      }
      if (end - i >= 3) {
        final run = events.sublist(i, end);
        children.add(
          _HistoryGroupTile(
            events: run,
            children: [for (final e in run) tileFor(e, compact: true)],
          ),
        );
      } else {
        for (var k = i; k < end; k++) {
          children.add(tileFor(events[k]));
        }
      }
      i = end;
    }
    if (feed.loading) {
      children.add(
        const Padding(
          padding: EdgeInsets.all(16),
          child: Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          ),
        ),
      );
    }
    return RefreshIndicator(
      onRefresh: () => _load(type, reset: true),
      child: ListView(
        controller: feed.scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.only(bottom: 24),
        children: children,
      ),
    );
  }
}

class _HistoryTile extends StatelessWidget {
  const _HistoryTile({
    required this.event,
    required this.onTap,
    required this.onDelete,
    required this.onUnwatch,
    this.compact = false,
    this.selectable = false,
    this.selected = false,
    this.onSelect,
  });

  /// Slimmer variant used inside an expanded group of episodes.
  final bool compact;
  final bool selectable;
  final bool selected;
  final VoidCallback? onSelect;

  final Map<String, dynamic> event;
  final VoidCallback onTap;
  final VoidCallback onDelete;
  final VoidCallback onUnwatch;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    final media = asMap(event['media']);
    final isEpisode = media.s('type') == 'episode';
    final poster = app.imageUrl(posterPathFor(media), size: 'w185');
    final title = media.s('show_title') ?? media.s('title') ?? '';
    final episode = isEpisode
        ? 'S${media.i('season_number')}E${media.i('episode_number')}'
              '${(media.s('title') ?? '').isEmpty ? '' : ' · ${media.s('title')}'}'
        : yearOf(media.s('release_date'));
    final time = event.s('watched_at') != null
        ? fmtDateTime(event.s('watched_at')).split(', ').last
        : '';
    final source = event.s('source');
    final progress = event.d('progress_percent');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Material(
        color: kSurface,
        borderRadius: BorderRadius.circular(kRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(kRadius),
          onTap: selectable ? onSelect : onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(8, 8, 2, 8),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(kRadius),
              border: Border.all(color: kBorder),
            ),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (selectable)
                  Checkbox(value: selected, onChanged: (_) => onSelect?.call()),
                SizedBox(
                  width: compact ? 44 : 58,
                  height: compact ? 66 : 87,
                  child: Poster(url: poster, title: title, radius: 7),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (episode.isNotEmpty)
                        Text(
                          episode,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 11, color: kMuted),
                        ),
                      const SizedBox(height: 4),
                      Row(
                        children: [
                          const Icon(
                            Icons.schedule_rounded,
                            size: 12,
                            color: kMuted,
                          ),
                          const SizedBox(width: 4),
                          Text(
                            time,
                            style: const TextStyle(fontSize: 11, color: kMuted),
                          ),
                          if (source != null &&
                              source.isNotEmpty &&
                              source != 'import' &&
                              source != 'manual') ...[
                            const SizedBox(width: 6),
                            TagChip(label: source),
                          ],
                          if (progress != null && progress > 0 && progress < 95)
                            Padding(
                              padding: const EdgeInsets.only(left: 6),
                              child: Text(
                                tr("{0}% watched", [progress.round()]),
                                style: const TextStyle(
                                  fontSize: 11,
                                  color: kMuted,
                                ),
                              ),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                PopupMenuButton<String>(
                  iconSize: 18,
                  onSelected: (value) {
                    if (value == 'delete') onDelete();
                    if (value == 'unwatch') onUnwatch();
                  },
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'unwatch',
                      child: Text(tr("Unwatch title")),
                    ),
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(tr("Delete entry")),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// One row standing in for several consecutive episodes of the same show.
/// Collapsed: poster, show title, "4 episodes · S1E1–E4" and the time span.
/// Tap to expand into the individual entries (each keeps its own menu).
class _HistoryGroupTile extends StatefulWidget {
  const _HistoryGroupTile({required this.events, required this.children});

  final List<Map<String, dynamic>> events;
  final List<Widget> children;

  @override
  State<_HistoryGroupTile> createState() => _HistoryGroupTileState();
}

class _HistoryGroupTileState extends State<_HistoryGroupTile> {
  bool _open = false;

  String _range() {
    final codes = <(int, int)>[];
    for (final event in widget.events) {
      final media = asMap(event['media']);
      final season = media.i('season_number');
      final episode = media.i('episode_number');
      if (season != null && episode != null) codes.add((season, episode));
    }
    if (codes.isEmpty) return '';
    codes.sort(
      (a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2),
    );
    final first = codes.first;
    final last = codes.last;
    if (first.$1 == last.$1) {
      return 'S${first.$1}E${first.$2}–E${last.$2}';
    }
    return 'S${first.$1}E${first.$2} – S${last.$1}E${last.$2}';
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    final media = asMap(widget.events.first['media']);
    final title = media.s('show_title') ?? media.s('title') ?? '';
    final poster = app.imageUrl(posterPathFor(media), size: 'w185');
    final count = widget.events.length;
    final range = _range();
    final subtitle = [
      tr("{0} episodes", [count]),
      if (range.isNotEmpty) range,
    ].join(' · ');

    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: Container(
        decoration: BoxDecoration(
          color: kSurface,
          borderRadius: BorderRadius.circular(kRadius),
          border: Border.all(color: kBorder),
        ),
        child: Column(
          children: [
            Semantics(
              button: true,
              expanded: _open,
              label:
                  '$title, $subtitle. ${_open ? tr("Collapse") : tr("Expand")}',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(kRadius),
                onTap: () => setState(() => _open = !_open),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 58,
                        height: 87,
                        child: Poster(url: poster, title: title, radius: 7),
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              subtitle,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 12,
                                color: kBody,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Icon(
                        _open
                            ? Icons.expand_less_rounded
                            : Icons.expand_more_rounded,
                        color: kMuted,
                      ),
                    ],
                  ),
                ),
              ),
            ),
            if (_open) ...[
              const Divider(height: 1),
              Padding(
                padding: const EdgeInsets.only(bottom: 4),
                child: Column(children: widget.children),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
