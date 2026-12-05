part of 'common.dart';

class Poster extends StatelessWidget {
  const Poster({
    super.key,
    required this.url,
    this.title,
    this.radius = 10,
    this.fit = BoxFit.cover,
  });

  final String? url;
  final String? title;
  final double radius;
  final BoxFit fit;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    // Small posters (list rows, calendar) already sit next to their title, so
    // repeating it inside a 50px box only wraps it letter by letter. Show the
    // title only when there is room, and keep it out of the accessibility tree
    // either way (the visible title next to it is what gets read).
    final placeholder = ExcludeSemantics(
      child: Container(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF2F2F35), Color(0xFF1C1C20)],
          ),
        ),
        alignment: Alignment.center,
        padding: const EdgeInsets.all(6),
        child: LayoutBuilder(
          builder: (context, constraints) {
            final roomy =
                constraints.maxWidth >= 96 && constraints.maxHeight >= 120;
            return Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.movie_outlined,
                  color: kMuted,
                  size: roomy ? 26 : 22,
                ),
                if (title != null && roomy) ...[
                  const SizedBox(height: 4),
                  Text(
                    truncate(title, 40),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: kMuted),
                  ),
                ],
              ],
            );
          },
        ),
      ),
    );

    // A hairline border keeps dark posters from dissolving into the page.
    return Semantics(
      image: true,
      label: title == null || title!.isEmpty ? tr("Poster") : title!,
      excludeSemantics: true,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(radius),
          border: Border.all(color: Colors.white.withValues(alpha: 0.07)),
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(radius),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth.isFinite
                  ? (constraints.maxWidth *
                            MediaQuery.devicePixelRatioOf(context))
                        .round()
                  : null;
              return CachedArtwork(
                url: url,
                fit: fit,
                placeholder: placeholder,
                cacheWidth: width,
              );
            },
          ),
        ),
      ),
    );
  }
}

/// Disk-cached network artwork. Public posters hit the server image proxy with
/// the session header; on failure we retry the public TMDB/TVDB URL without it.
class CachedArtwork extends StatelessWidget {
  const CachedArtwork({
    super.key,
    required this.url,
    this.fit = BoxFit.cover,
    this.placeholder,
    this.cacheWidth,
  });

  final String? url;
  final BoxFit fit;
  final Widget? placeholder;

  /// Decode target in physical pixels. Without it, a full-screen backdrop is
  /// decoded at source resolution and held in memory twice.
  final int? cacheWidth;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    final empty = placeholder ?? Container(color: kCard);
    if (url == null || url!.isEmpty) return empty;
    final width =
        (cacheWidth ??
                (MediaQuery.sizeOf(context).width *
                        MediaQuery.devicePixelRatioOf(context))
                    .round())
            .clamp(160, 2048)
            .toInt();
    return CachedNetworkImage(
      imageUrl: url!,
      httpHeaders: app.imageHeaders(url),
      fit: fit,
      memCacheWidth: width,
      maxWidthDiskCache: width,
      fadeInDuration: const Duration(milliseconds: 160),
      placeholder: (_, __) => empty,
      errorWidget: (context, failedUrl, error) {
        final direct = app.directImageUrl(failedUrl);
        if (direct == null) return empty;
        return CachedNetworkImage(
          imageUrl: direct,
          fit: fit,
          memCacheWidth: width,
          maxWidthDiskCache: width,
          fadeInDuration: const Duration(milliseconds: 160),
          placeholder: (_, __) => empty,
          errorWidget: (_, __, ___) => empty,
        );
      },
    );
  }
}

class MediaCard extends StatelessWidget {
  const MediaCard({
    super.key,
    required this.item,
    this.width = 124,
    this.showSubtitle = true,
    this.onTap,
    this.onWatchToggle,
    this.hero = false,
    this.selectable = false,
    this.selected = false,
    this.onSelect,
    this.onLongPress,
  });

  final Map<String, dynamic> item;
  final double width;
  final bool showSubtitle;
  final VoidCallback? onTap;
  final Future<void> Function()? onWatchToggle;
  final bool hero;
  final bool selectable;
  final bool selected;
  final VoidCallback? onSelect;
  final VoidCallback? onLongPress;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    final type = item.s('type');
    final isEpisode = type == 'episode';
    final isPerson = type == 'person';
    final posterPath = posterPathFor(item);
    final url = app.imageUrl(posterPath, size: 'w342');
    final rawTitle = item.s('title') ?? item.s('name') ?? '';
    final showTitle = item.s('show_title') ?? '';
    final title = isEpisode && showTitle.isNotEmpty ? showTitle : rawTitle;
    final year = yearOf(item.s('release_date') ?? item.s('first_air_date'));
    final rating = item.d('tmdb_rating');
    final watched = item.b('watched') || (item.d('play_count') ?? 0) > 0;

    String subtitle = '';
    if (isEpisode) {
      final se = [
        if (item.i('season_number') != null) 'S${item.i('season_number')}',
        if (item.i('episode_number') != null) 'E${item.i('episode_number')}',
      ].join();
      subtitle = [se, rawTitle].where((e) => e.isNotEmpty).join(' · ');
    } else if (isPerson) {
      subtitle = item.s('known_for_department') ?? tr("Person");
    } else {
      subtitle = [
        year,
        type == 'series' ? tr("Series") : tr("Movie"),
      ].where((e) => e.isNotEmpty).join(' · ');
    }

    return Semantics(
      container: true,
      button: true,
      label: subtitle.isEmpty ? title : '$title, $subtitle',
      excludeSemantics: true,
      child: SizedBox(
        width: width,
        child: InkWell(
          borderRadius: BorderRadius.circular(10),
          onTap: selectable
              ? onSelect
              : (onTap ?? () => openMedia(context, item)),
          onLongPress: onLongPress,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Stack(
                children: [
                  AspectRatio(
                    aspectRatio: isPerson ? 1 : 2 / 3,
                    child: Poster(
                      url: url,
                      title: title,
                      radius: isPerson ? 100 : 10,
                    ),
                  ),
                  if (rating != null && rating > 0 && !isPerson)
                    Positioned(
                      left: 6,
                      top: 6,
                      child: Semantics(
                        label: tr("Rating {0}", [fmtRating(rating)]),
                        excludeSemantics: true,
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 6,
                            vertical: 3,
                          ),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(
                              color: Colors.white.withValues(alpha: 0.1),
                            ),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(
                                Icons.star_rounded,
                                size: 11,
                                color: kAmber,
                              ),
                              const SizedBox(width: 2),
                              Text(
                                fmtRating(rating),
                                style: const TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  if (watched && !isPerson)
                    Positioned(
                      right: 6,
                      top: 6,
                      child: Semantics(
                        label: tr("Watched"),
                        excludeSemantics: true,
                        child: Container(
                          padding: const EdgeInsets.all(3),
                          decoration: BoxDecoration(
                            color: kGreen,
                            shape: BoxShape.circle,
                            boxShadow: [
                              BoxShadow(
                                color: Colors.black.withValues(alpha: 0.4),
                                blurRadius: 4,
                              ),
                            ],
                          ),
                          child: const Icon(
                            Icons.check_rounded,
                            size: 11,
                            color: Colors.black,
                          ),
                        ),
                      ),
                    ),
                  if (selectable)
                    Positioned(
                      left: 4,
                      bottom: 4,
                      child: Checkbox(
                        value: selected,
                        onChanged: (_) => onSelect?.call(),
                        fillColor: WidgetStatePropertyAll(
                          selected ? kAccent : Colors.black54,
                        ),
                      ),
                    ),
                  if (onWatchToggle != null && !watched && !isPerson)
                    Positioned(
                      right: 6,
                      bottom: 6,
                      child: Material(
                        color: Colors.black.withValues(alpha: 0.7),
                        shape: const CircleBorder(),
                        child: Tooltip(
                          message: tr("Mark watched"),
                          child: InkWell(
                            customBorder: const CircleBorder(),
                            onTap: () {
                              HapticFeedback.lightImpact();
                              onWatchToggle!.call();
                            },
                            child: const Padding(
                              padding: EdgeInsets.all(4),
                              child: Icon(
                                Icons.check_rounded,
                                size: 18,
                                color: Colors.white,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                truncate(title, 46),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 13,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (showSubtitle && subtitle.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 2),
                  child: Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 11, color: kMuted),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
