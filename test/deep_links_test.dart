import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/deep_links.dart';

void main() {
  test('parses Scrob and TMDB detail links', () {
    expect(parseDeepLink('https://scrob.example.com/movie/603')?.tmdbId, 603);
    expect(
      parseDeepLink('https://scrob.example.com/movie/603')?.isShow,
      isFalse,
    );
    expect(parseDeepLink('https://scrob.example.com/show/1399')?.tmdbId, 1399);
    expect(
      parseDeepLink('https://scrob.example.com/show/1399')?.isShow,
      isTrue,
    );
    expect(
      parseDeepLink('https://www.themoviedb.org/tv/1399-game-of-thrones')
          ?.isShow,
      isTrue,
    );
  });

  test('parses iOS custom links without changing HTTPS links', () {
    expect(parseDeepLink('scrobr://movie/603')?.tmdbId, 603);
    expect(parseDeepLink('scrobr://show/1399')?.isShow, isTrue);
    expect(parseDeepLink('scrobr:///movie/603')?.tmdbId, 603);
    expect(parseDeepLink('scrobr://profile/603'), isNull);
  });

  test('ignores unrelated and malformed links', () {
    expect(parseDeepLink('https://scrob.example.com/profile'), isNull);
    expect(
      parseDeepLink('https://scrob.example.com/movie/not-a-number'),
      isNull,
    );
    expect(parseDeepLink('not a link'), isNull);
    expect(parseDeepLink('mailto:test@example.com'), isNull);
  });
}
