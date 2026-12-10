import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/nav.dart';
import '../core/timing.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

class SearchScreen extends StatefulWidget {
  const SearchScreen({super.key, this.initialType = 'movie'});

  final String initialType;

  @override
  State<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends State<SearchScreen> {
  final _controller = TextEditingController();
  final _focus = FocusNode();
  final _scroll = ScrollController();
  Timer? _debounce;
  String _type = 'movie';
  String _query = '';
  int _page = 1;
  int _totalPages = 1;
  int _requestId = 0;
  bool _loading = false;
  String? _error;
  List<Map<String, dynamic>> _results = [];
  List<Map<String, dynamic>> _users = [];
  final _speech = SpeechToText();
  List<String> _recent = [];
  bool _speechAvailable = false;

  @override
  void initState() {
    super.initState();
    _type = widget.initialType;
    _focus.requestFocus();
    _loadRecent();
    _speech.initialize(onStatus: (_) {}, onError: (_) {}).then((available) {
      if (mounted) setState(() => _speechAvailable = available);
    });
    _scroll.addListener(() {
      if (_scroll.position.pixels > _scroll.position.maxScrollExtent - 400) {
        _loadMore();
      }
    });
  }

  Future<void> _loadRecent() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getStringList('scrobr_recent_searches') ?? const [];
    if (mounted) setState(() => _recent = saved);
  }

  Future<void> _rememberQuery(String value) async {
    final query = value.trim();
    if (query.length < 2) return;
    final next = [
      query,
      ..._recent.where((item) => item.toLowerCase() != query.toLowerCase()),
    ].take(8).toList();
    setState(() => _recent = next);
    final prefs = await SharedPreferences.getInstance();
    await prefs.setStringList('scrobr_recent_searches', next);
  }

  Future<void> _listen() async {
    if (!_speechAvailable) return;
    await _speech.listen(
      onResult: (result) {
        final words = result.recognizedWords;
        _controller.text = words;
        _controller.selection = TextSelection.collapsed(offset: words.length);
        _query = words.trim();
        if (_query.length >= 2) _search(reset: true);
      },
    );
  }

  @override
  void dispose() {
    _debounce?.cancel();
    _speech.stop();
    _controller.dispose();
    _focus.dispose();
    _scroll.dispose();
    super.dispose();
  }

  void _onChanged(String value) {
    _debounce?.cancel();
    final q = value.trim();
    if (q.length < 2) {
      _clearResults(clearQuery: true);
      return;
    }
    if (q == _query) return;
    _query = q;
    _debounce = Timer(searchDebounce, () {
      if (mounted) _search(reset: true);
    });
  }

  void _clearResults({bool clearQuery = false}) {
    _debounce?.cancel();
    _requestId++;
    if (clearQuery) _query = '';
    if (!mounted) return;
    setState(() {
      _loading = false;
      _error = null;
      _results = [];
      _users = [];
      _page = 1;
      _totalPages = 1;
    });
  }

  Future<void> _search({bool reset = false}) async {
    if (_query.length < 2) return;
    // Pagination still waits for the current page; a reset or a changed query
    // supersedes it. The request id makes stale responses harmless instead of
    // silently dropping the newest query.
    if (!reset && (_loading || _page > _totalPages)) return;
    final requestId = ++_requestId;
    final query = _query;
    final type = _type;
    final page = reset ? 1 : _page;
    setState(() {
      _loading = true;
      _error = null;
      if (reset) {
        _page = 1;
        _totalPages = 1;
        _results = [];
        _users = [];
      }
    });
    final app = ScrobScope.of(context);
    try {
      if (type == 'user') {
        final data = asMap(await app.get('/profile/search', {'q': query}));
        if (!mounted || requestId != _requestId) return;
        setState(() {
          _users = data.maps('results');
          _totalPages = 1;
        });
      } else {
        final data = asMap(
          await app.get('/media/search', {
            'q': query,
            'type': type,
            'page': page,
          }),
        );
        if (!mounted || requestId != _requestId) return;
        setState(() {
          _results.addAll(data.maps('results'));
          _totalPages = data.i('total_pages') ?? 1;
          _page = page + 1;
        });
      }
    } catch (e) {
      if (mounted && requestId == _requestId) {
        setState(() => _error = friendlyError(e));
      }
    } finally {
      if (mounted && requestId == _requestId) {
        setState(() => _loading = false);
      }
    }
  }

  void _loadMore() {
    if (_type == 'user') return;
    if (!_loading && _page <= _totalPages && _query.length >= 2) {
      _search();
    }
  }

  void _setType(String value) {
    if (value == _type) return;
    _requestId++;
    setState(() {
      _type = value;
      _results = [];
      _users = [];
      _page = 1;
      _totalPages = 1;
      _error = null;
      _loading = false;
    });
    if (_query.length >= 2) _search(reset: true);
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: TextField(
          controller: _controller,
          focusNode: _focus,
          onChanged: _onChanged,
          onSubmitted: (v) {
            final q = v.trim();
            if (q.length < 2) {
              _clearResults(clearQuery: true);
              return;
            }
            _query = q;
            _rememberQuery(q);
            _search(reset: true);
          },
          decoration: InputDecoration(
            hintText: _type == 'user'
                ? tr("Search people")
                : tr("Search movies, shows, people"),
            prefixIcon: const Icon(Icons.search_rounded),
            isDense: true,
            suffixIcon: _controller.text.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      _controller.clear();
                      _clearResults(clearQuery: true);
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
        actions: [
          if (_speechAvailable)
            IconButton(
              tooltip: tr("Search by voice"),
              onPressed: _listen,
              icon: const Icon(Icons.mic_none_rounded),
            ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 8),
            child: SegmentedTabs<String>(
              segments: [
                ButtonSegment(value: 'movie', label: Text(tr("Movies"))),
                ButtonSegment(value: 'series', label: Text(tr("Shows"))),
                ButtonSegment(value: 'person', label: Text(tr("People"))),
                ButtonSegment(value: 'user', label: Text(tr("Users"))),
              ],
              selected: {_type},
              onSelectionChanged: (value) => _setType(value.first),
            ),
          ),
          Expanded(child: _buildResults()),
        ],
      ),
    );
  }

  Widget _buildResults() {
    if (_query.isEmpty) {
      if (_recent.isEmpty) {
        return EmptyState(
          title: tr("Find something to watch"),
          body: tr(
            "Search TMDB for movies, shows and people, or find other Scrob users.",
          ),
          icon: Icons.search_rounded,
        );
      }
      return ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
        children: [
          Text(
            tr("Recent searches"),
            style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final query in _recent)
                ActionChip(
                  avatar: const Icon(Icons.history_rounded, size: 16),
                  label: Text(query),
                  onPressed: () {
                    _controller.text = query;
                    _controller.selection = TextSelection.collapsed(
                      offset: query.length,
                    );
                    _query = query;
                    _search(reset: true);
                  },
                ),
            ],
          ),
        ],
      );
    }
    if (_query.length < 2) {
      return EmptyState(
        title: tr("Keep typing"),
        body: tr("Enter at least 2 characters to search."),
        icon: Icons.keyboard_rounded,
      );
    }
    if (_loading && _results.isEmpty && _users.isEmpty) {
      return const PosterGridSkeleton();
    }
    if (_error != null && _results.isEmpty && _users.isEmpty) {
      return ErrorView(message: _error!, onRetry: () => _search(reset: true));
    }

    if (_type == 'user') {
      if (_users.isEmpty) {
        return EmptyState(title: tr("No users found"));
      }
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        itemCount: _users.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final user = _users[index];
          final avatar = ScrobScope.of(context).imageUrl(user.s('avatar_url'));
          return PersonTile(
            avatarUrl: avatar,
            name: user.s('display_name') ?? user.s('username') ?? '',
            subtitle: '@${user.s('username') ?? ''}',
            onTap: () {
              final id = user.i('id');
              if (id != null) openProfile(context, id);
            },
          );
        },
      );
    }

    if (_results.isEmpty) {
      return EmptyState(title: tr("No results"));
    }
    if (_type == 'person') {
      return ListView.separated(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
        itemCount: _results.length,
        separatorBuilder: (_, __) => const SizedBox(height: 8),
        itemBuilder: (context, index) {
          final person = _results[index];
          final avatar = ScrobScope.of(context)
              .imageUrl(person.s('poster_path'), size: 'w185');
          return PersonTile(
            avatarUrl: avatar,
            name: person.s('title') ?? '',
            subtitle: person.s('known_for_department') ?? tr("Person"),
            onTap: () {
              final id = person.i('tmdb_id');
              if (id != null) openPerson(context, id);
            },
          );
        },
      );
    }

    return GridView.builder(
      controller: _scroll,
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 150,
        mainAxisSpacing: 16,
        crossAxisSpacing: 10,
        childAspectRatio: 0.50,
      ),
      itemCount: _results.length + (_loading ? 1 : 0),
      itemBuilder: (context, index) {
        if (index >= _results.length) {
          return const Center(
            child: SizedBox(
              width: 20,
              height: 20,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        final item = _results[index];
        return LayoutBuilder(
          builder: (context, constraints) =>
              MediaCard(item: item, width: constraints.maxWidth),
        );
      },
    );
  }
}
