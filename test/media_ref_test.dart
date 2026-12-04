import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/models/media_ref.dart';

void main() {
  test('builds a stable identity from a media map', () {
    final ref = MediaRef.fromMap({
      'type': 'movie',
      'title': 'Alien',
      'tmdb_id': 348,
      'id': 9,
    });
    expect(ref.key, 'movie:348');
    expect(ref.title, 'Alien');
    expect(
      ref,
      const MediaRef(type: 'movie', title: 'Other title', tmdbId: 348),
    );
  });

  test('falls back to the requested type and id', () {
    final ref = MediaRef.fromMap({'title': 'Show'}, fallbackType: 'series');
    expect(ref.type, 'series');
    expect(ref.key, 'series:Show');
  });
}
