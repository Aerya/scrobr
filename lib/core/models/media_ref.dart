/// Minimal immutable identity for a media row. Bulk selection and deep links
/// should not pass raw maps around just to know what was selected.
class MediaRef {
  const MediaRef({
    required this.type,
    required this.title,
    this.tmdbId,
    this.id,
  });

  factory MediaRef.fromMap(Map<String, dynamic> item, {String? fallbackType}) {
    final rawType = item['type'] ?? item['media_type'] ?? fallbackType ?? '';
    final tmdb = item['tmdb_id'] ?? item['id'];
    return MediaRef(
      type: rawType.toString(),
      title: (item['title'] ?? item['name'] ?? '').toString(),
      tmdbId: tmdb is int ? tmdb : int.tryParse('$tmdb'),
      id: item['id'] is int ? item['id'] as int : null,
    );
  }

  final String type;
  final String title;
  final int? tmdbId;
  final int? id;

  String get key => '$type:${tmdbId ?? id ?? title}';

  @override
  bool operator ==(Object other) =>
      other is MediaRef &&
      other.type == type &&
      other.tmdbId == tmdbId &&
      other.id == id;

  @override
  int get hashCode => Object.hash(type, tmdbId, id);
}
