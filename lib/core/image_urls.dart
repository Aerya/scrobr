/// Image URL construction and proxy headers, separated from AppState so the
/// rules can be tested without a live session.
class ImageUrls {
  ImageUrls({
    required this.proxyUrl,
    required this.token,
    required this.apiKey,
    required this.avatarVersion,
    required this.hasServer,
    required this.gateKey,
  });

  final String Function() proxyUrl;
  final String? Function() token;
  final String? Function() apiKey;
  final int Function() avatarVersion;
  final bool Function() hasServer;
  final String gateKey;

  String? url(String? path, {String size = 'w500'}) {
    if (path == null || path.isEmpty) return null;
    final proxy = proxyUrl();
    if (path.startsWith('/')) {
      var result = '$proxy$path';
      if (path.contains('/profile/avatar/')) {
        result =
            '$result${result.contains('?') ? '&' : '?'}v=${avatarVersion()}';
      }
      return result;
    }
    // The image proxy accepts a JWT, not an API key. In API-key mode use the
    // public TMDB/TVDB URL directly so covers still render.
    final key = apiKey();
    if (key != null && key.isNotEmpty && token() == null) {
      if (path.startsWith('http://') || path.startsWith('https://')) {
        return path;
      }
    }
    final tmdb = RegExp(r'image\.tmdb\.org/t/p/[^/]+(/.*)$').firstMatch(path);
    if (tmdb != null) return '$proxy/media/image/$size${tmdb.group(1)}';
    final tvdb = RegExp(r'artworks\.thetvdb\.com(/.*)$').firstMatch(path);
    if (tvdb != null) return '$proxy/media/image/tvdb${tvdb.group(1)}';
    return path;
  }

  /// Public fallback for a proxied poster URL, used only when the
  /// authenticated image proxy fails. TMDB artwork is public.
  String? directUrl(String? value) {
    if (value == null) return null;
    final tmdb = RegExp(r'/api/proxy/media/image/(w\d+|original)/(.+)$')
        .firstMatch(value);
    if (tmdb != null) {
      return 'https://image.tmdb.org/t/p/${tmdb.group(1)}/${tmdb.group(2)}';
    }
    final tvdb = RegExp(r'/api/proxy/media/image/tvdb(/.*)$').firstMatch(value);
    if (tvdb != null) {
      return 'https://artworks.thetvdb.com${tvdb.group(1)}';
    }
    return null;
  }

  /// Headers for own-proxy images. The media-image endpoint requires a JWT
  /// even though posters contain no private data. Dart's HttpClient strips
  /// Authorization/Cookie on cross-origin redirects, so the header cannot leak
  /// when the proxy 302s to image.tmdb.org.
  Map<String, String>? headers(String? value) {
    if (!hasServer() || value == null || !value.startsWith(proxyUrl())) {
      return null;
    }
    final session = token();
    final key = apiKey();
    return {
      if (session != null) 'Authorization': 'Bearer $session',
      'X-Api-Key': (key != null && key.isNotEmpty) ? key : gateKey,
    };
  }
}
