import 'package:material_ui/material_ui.dart' hide Text;

import '../core/actions.dart';
import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/list_imports.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../core/timing.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import 'list_detail_screen.dart';

class ListsScreen extends StatefulWidget {
  const ListsScreen({super.key});

  @override
  State<ListsScreen> createState() => _ListsScreenState();
}

class _ListsScreenState extends State<ListsScreen> {
  String _tab = 'mine';
  Future<List<Map<String, dynamic>>>? _future;
  bool _selecting = false;
  final Set<int> _selected = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final app = ScrobScope.read(context);
    const ttl = listCacheTtl;
    if (_tab == 'mine') {
      final data = asMap(await app.get('/lists', null, ttl));
      return data.maps('lists');
    }

    // /lists/public intentionally excludes the caller's own lists. Merge the
    // user's public lists back in so the Public tab reflects the privacy
    // setting they just changed.
    final own = asMap(await app.get('/lists', null, ttl)).maps('lists');
    final ownPublic = own.where((list) => list.s('privacy_level') == 'public');
    final community = <Map<String, dynamic>>[];
    try {
      final data = asMap(await app.get('/lists/public', null, ttl));
      community.addAll(data.maps('lists'));
    } catch (_) {
      // Own public lists are still useful when the community feed fails.
    }
    final seen = <int>{};
    final merged = <Map<String, dynamic>>[];
    for (final list in ownPublic) {
      final id = list.i('id');
      if (id == null || !seen.add(id)) continue;
      merged.add({...list, 'username': app.displayName});
    }
    for (final list in community) {
      final id = list.i('id');
      if (id == null || !seen.add(id)) continue;
      merged.add(list);
    }
    return merged;
  }

  void _reload() => setState(() => _future = _load());

  Future<void> _deleteSelected() async {
    final ids = _selected.toList();
    if (ids.isEmpty) return;
    final app = ScrobScope.read(context);
    setState(() {
      _selecting = false;
      _selected.clear();
    });
    var deleted = 0;
    for (final id in ids) {
      try {
        await app.delete('/lists/$id');
        deleted++;
      } catch (_) {
        // Keep going; report the partial count.
      }
    }
    _reload();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          deleted == ids.length
              ? tr("Deleted {0} lists", [deleted])
              : tr("Deleted {0} of {1} lists", [deleted, ids.length]),
        ),
      ),
    );
  }

  Future<void> _startImport(ListImportSource source) async {
    final input = TextEditingController();
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Import {0}", [source.label])),
        content: TextField(
          controller: input,
          autofocus: true,
          decoration: InputDecoration(
            labelText: tr("List ID or URL"),
            hintText: source.hint,
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, input.text.trim()),
            child: Text(tr("Import")),
          ),
        ],
      ),
    );
    input.dispose();
    if (value == null || value.isEmpty || !mounted) return;
    await _runImport(source, value);
  }

  Future<void> _runImport(ListImportSource source, String value) async {
    final app = ScrobScope.of(context);
    try {
      final response = asMap(
        await app.post(source.path, listImportBody(value)),
      );
      _reload();
      final jobId = listImportJobId(response);
      if (jobId == null) {
        if (!mounted) return;
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("Import started"))));
        return;
      }
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr("Import started"))));
      for (var attempt = 0; attempt < 120; attempt++) {
        await Future<void>.delayed(const Duration(seconds: 1));
        if (!mounted) return;
        final job = asMap(await app.get('/lists/import/jobs/$jobId'));
        if (listImportFinished(job)) {
          _reload();
          if (!mounted) return;
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(listImportSummary(job))));
          return;
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(tr("Import is still running"))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not import list: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Future<void> _create() async {
    final name = TextEditingController();
    final description = TextEditingController();
    var privacy = 'private';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(tr("New list")),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: InputDecoration(labelText: tr("Name")),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: description,
                  decoration: InputDecoration(labelText: tr("Description")),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: privacy,
                  items: [
                    DropdownMenuItem(
                      value: 'private',
                      child: Text(tr("Private")),
                    ),
                    DropdownMenuItem(
                      value: 'friends_only',
                      child: Text(tr("Friends only")),
                    ),
                    DropdownMenuItem(
                      value: 'public',
                      child: Text(tr("Public")),
                    ),
                  ],
                  onChanged: (v) => setState(() => privacy = v ?? 'private'),
                  decoration: InputDecoration(labelText: tr("Privacy")),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr("Cancel")),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr("Create")),
            ),
          ],
        ),
      ),
    );
    if (ok != true) {
      name.dispose();
      description.dispose();
      return;
    }
    try {
      final list = asMap(
        await ScrobScope.of(context).post('/lists', {
          'name': name.text.trim(),
          'description': description.text.trim().isEmpty
              ? null
              : description.text.trim(),
          'privacy_level': privacy,
        }),
      );
      _reload();
      if (mounted && list.i('id') != null) {
        pushScreen(context, ListDetailScreen(listId: list.i('id')!));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not create list: {0}", [friendlyError(e)])),
          ),
        );
      }
    } finally {
      name.dispose();
      description.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Lists")),
        actions: [
          if (_tab == 'mine')
            IconButton(
              tooltip: _selecting ? tr("Cancel selection") : tr("Select lists"),
              onPressed: () => setState(() {
                _selecting = !_selecting;
                if (!_selecting) _selected.clear();
              }),
              icon: Icon(
                _selecting ? Icons.close_rounded : Icons.checklist_rounded,
              ),
            ),
          if (_tab == 'mine') ...[
            PopupMenuButton<ListImportSource>(
              tooltip: tr("Import a list"),
              icon: const Icon(Icons.playlist_add_rounded),
              onSelected: _startImport,
              itemBuilder: (_) => [
                for (final source in listImportSources)
                  PopupMenuItem(value: source, child: Text(source.label)),
              ],
            ),
            IconButton(onPressed: _create, icon: const Icon(Icons.add_rounded)),
          ],
        ],
      ),
      bottomNavigationBar: _selecting
          ? BottomAppBar(
              child: Row(
                children: [
                  Text(tr("{0} selected", [_selected.length])),
                  const Spacer(),
                  TextButton(
                    onPressed: _selected.isEmpty ? _deleteSelected : null,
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
                ButtonSegment(value: 'mine', label: Text(tr("My lists"))),
                ButtonSegment(value: 'public', label: Text(tr("Public"))),
              ],
              selected: {_tab},
              onSelectionChanged: (value) {
                setState(() => _tab = value.first);
                _reload();
              },
            ),
          ),
          Expanded(
            child: FutureBuilder<List<Map<String, dynamic>>>(
              future: _future,
              builder: (context, snapshot) {
                if (snapshot.connectionState == ConnectionState.waiting) {
                  return ListView(
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
                    children: [
                      for (var i = 0; i < 5; i++)
                        const Padding(
                          padding: EdgeInsets.only(bottom: 8),
                          child: SkeletonBox(height: 96, radius: 14),
                        ),
                    ],
                  );
                }
                if (snapshot.hasError) {
                  return ErrorView(
                    message: friendlyError(snapshot.error),
                    onRetry: _reload,
                  );
                }
                final lists = snapshot.data ?? const [];
                if (lists.isEmpty) {
                  return EmptyState(
                    title: _tab == 'mine'
                        ? tr("No lists yet")
                        : tr("No public lists"),
                    body: _tab == 'mine'
                        ? tr(
                            "Create a list and add movies and shows from their pages.",
                          )
                        : null,
                  );
                }
                return RefreshIndicator(
                  onRefresh: () async {
                    _reload();
                    await _future;
                  },
                  child: ListView.separated(
                    padding: const EdgeInsets.fromLTRB(12, 4, 12, 24),
                    itemCount: lists.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, index) => _ListEntry(
                      list: lists[index],
                      showOwner: _tab == 'public',
                      selectable: _selecting && lists[index].i('id') != null,
                      selected:
                          lists[index].i('id') != null &&
                          _selected.contains(lists[index].i('id')),
                      onSelect: lists[index].i('id') == null
                          ? null
                          : () => setState(() {
                              final id = lists[index].i('id')!;
                              if (!_selected.add(id)) _selected.remove(id);
                            }),
                      onTap: () {
                        final id = lists[index].i('id');
                        if (id != null) {
                          pushScreen(
                            context,
                            ListDetailScreen(listId: id),
                          ).then((_) => _reload());
                        }
                      },
                      onDelete: _tab == 'mine'
                          ? () async {
                              final id = lists[index].i('id');
                              if (id == null) return;
                              final ok = await showDialog<bool>(
                                context: context,
                                builder: (context) => AlertDialog(
                                  title: Text(tr("Delete list?")),
                                  content: Text(
                                    tr(
                                      "Delete \"{0}\"? This cannot be undone.",
                                      [lists[index].s('name')],
                                    ),
                                  ),
                                  actions: [
                                    TextButton(
                                      onPressed: () =>
                                          Navigator.pop(context, false),
                                      child: Text(tr("Cancel")),
                                    ),
                                    FilledButton(
                                      onPressed: () =>
                                          Navigator.pop(context, true),
                                      child: Text(tr("Delete")),
                                    ),
                                  ],
                                ),
                              );
                              if (ok != true) return;
                              final deleted = lists[index];
                              try {
                                final app = ScrobScope.of(context);
                                await app.delete('/lists/$id');
                                _reload();
                                showUndoSnack(
                                  context,
                                  tr("List deleted"),
                                  () async {
                                    await app.post('/lists', {
                                      'name': deleted.s('name'),
                                      'description': deleted.s('description'),
                                      'privacy_level':
                                          deleted.s('privacy_level') ??
                                          'private',
                                    });
                                    _reload();
                                  },
                                );
                              } catch (e) {
                                if (context.mounted) {
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(
                                      content: Text(
                                        tr("Could not delete: {0}", [
                                          friendlyError(e),
                                        ]),
                                      ),
                                    ),
                                  );
                                }
                              }
                            }
                          : null,
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _ListEntry extends StatelessWidget {
  const _ListEntry({
    required this.list,
    required this.onTap,
    this.showOwner = false,
    this.onDelete,
    this.selectable = false,
    this.selected = false,
    this.onSelect,
  });

  final Map<String, dynamic> list;
  final VoidCallback onTap;
  final bool showOwner;
  final VoidCallback? onDelete;
  final bool selectable;
  final bool selected;
  final VoidCallback? onSelect;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    final previews = list.maps('preview_posters');
    final privacy = list.s('privacy_level') ?? '';
    return Material(
      color: kSurface,
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: selectable ? onSelect : onTap,
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: kBorder),
          ),
          child: Row(
            children: [
              if (selectable)
                Checkbox(value: selected, onChanged: (_) => onSelect?.call()),
              SizedBox(
                width: 84,
                height: 80,
                child: previews.isEmpty
                    ? Container(
                        decoration: BoxDecoration(
                          color: kAccent.withValues(alpha: 0.1),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(
                          Icons.video_library_outlined,
                          color: kAccentSoft,
                        ),
                      )
                    : Stack(
                        children: [
                          for (
                            var i = previews.length < 3
                                ? previews.length - 1
                                : 2;
                            i >= 0;
                            i--
                          )
                            Positioned(
                              left: i * 16.0,
                              top: i * 4.0,
                              child: DecoratedBox(
                                decoration: BoxDecoration(
                                  borderRadius: BorderRadius.circular(6),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withValues(
                                        alpha: 0.5,
                                      ),
                                      blurRadius: 6,
                                      offset: const Offset(2, 0),
                                    ),
                                  ],
                                ),
                                child: SizedBox(
                                  width: 50,
                                  height: 72,
                                  child: Poster(
                                    url: app.imageUrl(
                                      previews[i].s('url'),
                                      size: 'w185',
                                    ),
                                    radius: 6,
                                  ),
                                ),
                              ),
                            ),
                        ],
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (list.b('is_watchlist'))
                          Padding(
                            padding: EdgeInsets.only(right: 5),
                            child: Icon(
                              Icons.bookmark_rounded,
                              size: 15,
                              color: kAccentSoft,
                            ),
                          ),
                        Expanded(
                          child: Text(
                            list.s('name') ?? '',
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontWeight: FontWeight.w800,
                              fontSize: 15,
                              letterSpacing: -0.2,
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (showOwner && list.s('username') != null)
                      Text(
                        '@${list.s('username')}',
                        style: TextStyle(fontSize: 11, color: kAccentSoft),
                      ),
                    if (list.s('description') != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          list.s('description')!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontSize: 12, color: kMuted),
                        ),
                      ),
                    const SizedBox(height: 8),
                    Row(
                      children: [
                        Text(
                          tr("{0} items", [list.i('item_count') ?? 0]),
                          style: const TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            color: kBody,
                          ),
                        ),
                        if (privacy.isNotEmpty) ...[
                          const SizedBox(width: 8),
                          TagChip(label: privacy),
                        ],
                      ],
                    ),
                  ],
                ),
              ),
              if (onDelete != null && !list.b('is_watchlist'))
                PopupMenuButton<String>(
                  iconSize: 18,
                  onSelected: (_) => onDelete!(),
                  itemBuilder: (_) => [
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(tr("Delete list")),
                    ),
                  ],
                ),
            ],
          ),
        ),
      ),
    );
  }
}
