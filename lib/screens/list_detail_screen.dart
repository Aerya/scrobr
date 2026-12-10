import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/list_sort.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

class ListDetailScreen extends StatefulWidget {
  const ListDetailScreen({super.key, required this.listId});

  final int listId;

  @override
  State<ListDetailScreen> createState() => _ListDetailScreenState();
}

class _ListDetailScreenState extends State<ListDetailScreen> {
  Future<Map<String, dynamic>>? _future;
  ListSort _sort = ListSort.added;
  int _randomSeed = 0;
  bool _sortRestored = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (!_sortRestored) {
      _sortRestored = true;
      _sort = listSortFromId(ScrobScope.of(context).listSortFor(widget.listId));
    }
    _future ??= _load();
  }

  Future<Map<String, dynamic>> _load() async =>
      asMap(await ScrobScope.of(context).get('/lists/${widget.listId}'));

  void _reload() => setState(() => _future = _load());

  Future<void> _edit(Map<String, dynamic> list) async {
    final name = TextEditingController(text: list.s('name'));
    final description = TextEditingController(text: list.s('description'));
    final isWatchlist = list.b('is_watchlist');
    var privacy = list.s('privacy_level') ?? 'private';
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(tr("Edit list")),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: name,
                  readOnly: isWatchlist,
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
                  onChanged: isWatchlist
                      ? null
                      : (v) => setState(() => privacy = v ?? 'private'),
                  decoration: InputDecoration(labelText: tr("Privacy")),
                ),
                if (isWatchlist)
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      tr("The watchlist is always private."),
                      style: TextStyle(fontSize: 12, color: kMuted),
                    ),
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
              child: Text(tr("Save")),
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
      final body = <String, dynamic>{
        'name': name.text.trim(),
        'description': description.text.trim().isEmpty
            ? null
            : description.text.trim(),
      };
      if (!isWatchlist) body['privacy_level'] = privacy;
      await ScrobScope.of(context).patch('/lists/${widget.listId}', body);
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not update list: {0}", [friendlyError(e)])),
          ),
        );
      }
    } finally {
      name.dispose();
      description.dispose();
    }
  }

  Future<void> _deleteList() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Delete list?")),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Delete")),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ScrobScope.of(context).delete('/lists/${widget.listId}');
      if (mounted) Navigator.pop(context);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not delete list: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Future<void> _removeItem(int itemId) async {
    try {
      await ScrobScope.of(context)
          .delete('/lists/${widget.listId}/items/$itemId');
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not remove item: {0}", [friendlyError(e)])),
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
        title: Text(tr("List")),
        actions: [
          PopupMenuButton<ListSort>(
            tooltip: tr("Sort list"),
            icon: const Icon(Icons.sort_rounded),
            onSelected: (value) {
              final app = ScrobScope.of(context);
              setState(() {
                _sort = value;
                _randomSeed = DateTime.now().microsecondsSinceEpoch;
              });
              app.setListSortFor(widget.listId, value.id);
            },
            itemBuilder: (_) => [
              for (final option in listSortOptions)
                PopupMenuItem(
                  value: option,
                  child: Row(
                    children: [
                      SizedBox(
                        width: 24,
                        child: option == _sort
                            ? const Icon(Icons.check_rounded, size: 18)
                            : null,
                      ),
                      const SizedBox(width: 4),
                      Text(option.label),
                    ],
                  ),
                ),
            ],
          ),
          FutureBuilder<Map<String, dynamic>>(
            future: _future,
            builder: (context, snapshot) {
              final list = snapshot.data;
              if (list == null || !list.b('is_owner')) {
                return const SizedBox.shrink();
              }
              return PopupMenuButton<String>(
                onSelected: (value) {
                  if (value == 'edit') _edit(list);
                  if (value == 'delete' && !list.b('is_watchlist')) {
                    _deleteList();
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(value: 'edit', child: Text(tr("Edit list"))),
                  if (!list.b('is_watchlist'))
                    PopupMenuItem(
                      value: 'delete',
                      child: Text(tr("Delete list")),
                    ),
                ],
              );
            },
          ),
        ],
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const LoadingView();
          }
          if (snapshot.hasError) {
            return ErrorView(
              message: friendlyError(snapshot.error),
              onRetry: _reload,
            );
          }
          final list = snapshot.data ?? const {};
          final items = sortListItems(
            list.maps('items'),
            sort: _sort,
            randomSeed: _randomSeed,
          );
          return RefreshIndicator(
            onRefresh: () async {
              _reload();
              await _future;
            },
            child: ListView(
              padding: const EdgeInsets.only(bottom: 28),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        list.s('name') ?? '',
                        style: const TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                      if (list.s('description') != null) ...[
                        const SizedBox(height: 4),
                        Text(
                          list.s('description')!,
                          style: const TextStyle(
                            fontSize: 12,
                            color: kMuted,
                            height: 1.4,
                          ),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        tr("{0} items · {1} · {2}", [
                          list.i('item_count') ?? items.length,
                          list.s('privacy_level') ?? '',
                          _sort.label,
                        ]),
                        style: const TextStyle(fontSize: 11, color: kMuted),
                      ),
                    ],
                  ),
                ),
                if (items.isEmpty)
                  EmptyState(
                    title: tr("This list is empty"),
                    body: tr("Open a movie or show and use \"Add to list\"."),
                  )
                else
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    gridDelegate:
                        const SliverGridDelegateWithMaxCrossAxisExtent(
                          maxCrossAxisExtent: 150,
                          mainAxisSpacing: 16,
                          crossAxisSpacing: 10,
                          childAspectRatio: 0.50,
                        ),
                    itemCount: items.length,
                    itemBuilder: (context, index) {
                      final entry = items[index];
                      final media = asMap(entry['media']);
                      return GestureDetector(
                        onLongPress: list.b('is_owner')
                            ? () => _confirmRemove(entry)
                            : null,
                        child: LayoutBuilder(
                          builder: (context, constraints) => MediaCard(
                            item: media,
                            width: constraints.maxWidth,
                          ),
                        ),
                      );
                    },
                  ),
              ],
            ),
          );
        },
      ),
    );
  }

  Future<void> _confirmRemove(Map<String, dynamic> entry) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Remove from list?")),
        content: Text(asMap(entry['media']).s('title') ?? ''),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Remove")),
          ),
        ],
      ),
    );
    if (ok == true) {
      final id = entry.i('id');
      if (id != null) _removeItem(id);
    }
  }
}
