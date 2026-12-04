import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/image_urls.dart';

void main() {
  test('builds proxy image URLs and public fallbacks', () {
    final urls = ImageUrls(
      proxyUrl: () => 'https://scrob.test/api/proxy',
      token: () => 'jwt',
      apiKey: () => null,
      avatarVersion: () => 3,
      hasServer: () => true,
      gateKey: 'gate',
    );

    expect(
      urls.url('/profile/avatar/7'),
      'https://scrob.test/api/proxy/profile/avatar/7?v=3',
    );
    expect(
      urls.url('https://image.tmdb.org/t/p/w500/poster.jpg'),
      'https://scrob.test/api/proxy/media/image/w500/poster.jpg',
    );
    expect(
      urls.url('https://artworks.thetvdb.com/banners/x.jpg'),
      'https://scrob.test/api/proxy/media/image/tvdb/banners/x.jpg',
    );
    expect(
      urls.directUrl(
        'https://scrob.test/api/proxy/media/image/w500/poster.jpg',
      ),
      'https://image.tmdb.org/t/p/w500/poster.jpg',
    );
  });

  test('only sends proxy headers to the configured proxy', () {
    final urls = ImageUrls(
      proxyUrl: () => 'https://scrob.test/api/proxy',
      token: () => 'jwt',
      apiKey: () => null,
      avatarVersion: () => 0,
      hasServer: () => true,
      gateKey: 'gate',
    );
    expect(
      urls.headers('https://scrob.test/api/proxy/a.jpg')?['Authorization'],
      'Bearer jwt',
    );
    expect(urls.headers('https://image.tmdb.org/a.jpg'), isNull);
  });
}
