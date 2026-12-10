import 'package:material_ui/material_ui.dart' hide Text;

import '../core/actions.dart';
import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import 'common.dart';

class CommentsSection extends StatefulWidget {
  const CommentsSection({
    super.key,
    required this.mediaType,
    this.tmdbId,
    this.tvdbId,
    this.seasonNumber,
    this.episodeNumber,
    this.title = 'Comments',
  });

  final String mediaType;
  final int? tmdbId;
  final int? tvdbId;
  final int? seasonNumber;
  final int? episodeNumber;
  final String title;

  @override
  State<CommentsSection> createState() => _CommentsSectionState();
}

class _CommentsSectionState extends State<CommentsSection> {
  Future<List<Map<String, dynamic>>>? _future;
  final Set<int> _revealed = {};

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _future ??= _load();
  }

  Future<List<Map<String, dynamic>>> _load() async {
    final app = ScrobScope.of(context);
    final data = await app.get('/comments', {
      'media_type': widget.mediaType,
      if (widget.tmdbId != null) 'tmdb_id': widget.tmdbId,
      if (widget.tvdbId != null) 'tvdb_id': widget.tvdbId,
      if (widget.seasonNumber != null) 'season_number': widget.seasonNumber,
      if (widget.episodeNumber != null) 'episode_number': widget.episodeNumber,
    });
    return asMaps(data);
  }

  void _reload() {
    setState(() => _future = _load());
  }

  Future<void> _compose({Map<String, dynamic>? existing}) async {
    final app = ScrobScope.of(context);
    if (app.isApiKeyMode) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(tr("Comments need a password login, not an API key.")),
        ),
      );
      return;
    }
    final controller = TextEditingController(
      text: existing?.s('content') ?? '',
    );
    var spoiler = existing?.b('is_spoiler') ?? false;
    final result = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(
            existing == null ? tr("Add a comment") : tr("Edit comment"),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: controller,
                autofocus: true,
                minLines: 2,
                maxLines: 6,
                decoration: InputDecoration(
                  hintText: tr("Share your thoughts…"),
                ),
              ),
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                value: spoiler,
                onChanged: (v) => setState(() => spoiler = v ?? false),
                title: Text(
                  tr("Contains spoilers"),
                  style: TextStyle(fontSize: 12),
                ),
                controlAffinity: ListTileControlAffinity.leading,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr("Cancel")),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(existing == null ? tr("Post") : tr("Save")),
            ),
          ],
        ),
      ),
    );
    if (result != true) {
      controller.dispose();
      return;
    }
    try {
      if (existing == null) {
        await app.post('/comments', {
          'media_type': widget.mediaType,
          if (widget.tmdbId != null) 'tmdb_id': widget.tmdbId,
          if (widget.tvdbId != null) 'tvdb_id': widget.tvdbId,
          if (widget.seasonNumber != null) 'season_number': widget.seasonNumber,
          if (widget.episodeNumber != null)
            'episode_number': widget.episodeNumber,
          'content': controller.text,
          'is_spoiler': spoiler,
        });
      } else {
        await app.patch('/comments/${existing.i('id')}', {
          'content': controller.text,
          'is_spoiler': spoiler,
        });
      }
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not save comment: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    } finally {
      controller.dispose();
    }
  }

  Future<void> _delete(Map<String, dynamic> comment) async {
    final id = comment.i('id');
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Delete comment?")),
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
    final app = ScrobScope.of(context);
    try {
      await app.delete('/comments/$id');
      _reload();
      final content = comment.s('content') ?? '';
      if (content.isNotEmpty) {
        showUndoSnack(context, tr("Comment deleted"), () async {
          await app.post('/comments', {
            'media_type': widget.mediaType,
            if (widget.tmdbId != null) 'tmdb_id': widget.tmdbId,
            if (widget.tvdbId != null) 'tvdb_id': widget.tvdbId,
            if (widget.seasonNumber != null)
              'season_number': widget.seasonNumber,
            if (widget.episodeNumber != null)
              'episode_number': widget.episodeNumber,
            'content': content,
            'is_spoiler': comment.b('is_spoiler'),
          });
          _reload();
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not delete comment: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  tr(widget.title),
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              TextButton.icon(
                onPressed: () => _compose(),
                icon: const Icon(Icons.add_comment_outlined, size: 15),
                label: Text(tr("Comment"), style: TextStyle(fontSize: 11)),
              ),
            ],
          ),
          FutureBuilder<List<Map<String, dynamic>>>(
            future: _future,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Padding(
                  padding: EdgeInsets.all(8),
                  child: LinearProgressIndicator(minHeight: 2),
                );
              }
              if (snapshot.hasError) {
                return Text(
                  tr("Comments unavailable: {0}", [snapshot.error]),
                  style: const TextStyle(fontSize: 11, color: kMuted),
                );
              }
              final comments = snapshot.data ?? const [];
              if (comments.isEmpty) {
                return Text(
                  tr("No comments yet."),
                  style: TextStyle(fontSize: 12, color: kMuted),
                );
              }
              return Column(
                children: comments.map((comment) {
                  final id = comment.i('id') ?? 0;
                  final own = comment.i('user_id') == app.userId || app.isAdmin;
                  final spoiler = comment.b('is_spoiler');
                  final hidden = spoiler && !_revealed.contains(id);
                  return Container(
                    margin: const EdgeInsets.only(top: 8),
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            UserAvatar(
                              url: app.imageUrl(comment.s('avatar_url')),
                              name:
                                  comment.s('display_name') ??
                                  comment.s('username'),
                              size: 28,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                comment.s('display_name') ??
                                    comment.s('username') ??
                                    '',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            Text(
                              fmtDate(comment.s('created_at')),
                              style: const TextStyle(
                                fontSize: 9,
                                color: kMuted,
                              ),
                            ),
                            if (own)
                              PopupMenuButton<String>(
                                padding: EdgeInsets.zero,
                                iconSize: 16,
                                onSelected: (value) {
                                  if (value == 'edit') {
                                    _compose(existing: comment);
                                  } else if (value == 'delete') {
                                    _delete(comment);
                                  }
                                },
                                itemBuilder: (_) => [
                                  PopupMenuItem(
                                    value: 'edit',
                                    child: Text(tr("Edit")),
                                  ),
                                  PopupMenuItem(
                                    value: 'delete',
                                    child: Text(tr("Delete")),
                                  ),
                                ],
                              ),
                          ],
                        ),
                        const SizedBox(height: 6),
                        if (hidden)
                          TextButton(
                            onPressed: () => setState(() => _revealed.add(id)),
                            child: Text(
                              tr("Spoiler — tap to reveal"),
                              style: TextStyle(fontSize: 11),
                            ),
                          )
                        else
                          Text(
                            comment.s('content') ?? '',
                            style: const TextStyle(
                              fontSize: 12,
                              height: 1.4,
                              color: Color(0xFFD4D4D8),
                            ),
                          ),
                      ],
                    ),
                  );
                }).toList(),
              );
            },
          ),
        ],
      ),
    );
  }
}
