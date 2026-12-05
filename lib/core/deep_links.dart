import 'package:flutter/services.dart';

/// Native side sends the launching URL and any new VIEW intents here.
class DeepLinks {
  static const _channel = MethodChannel('com.dw.scrobr/deeplinks');

  static Future<String?> initial() async {
    try {
      return await _channel.invokeMethod<String>('getInitialLink');
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static void listen(void Function(String url) onLink) {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'link') {
        final url = call.arguments;
        if (url is String && url.isNotEmpty) onLink(url);
      }
      return null;
    });
  }
}

class DeepLinkTarget {
  const DeepLinkTarget({required this.tmdbId, required this.isShow});

  final int tmdbId;
  final bool isShow;
}

DeepLinkTarget? parseDeepLink(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || !const ['http', 'https', 'scrobr'].contains(uri.scheme)) {
    return null;
  }
  final segments = [
    if (uri.scheme == 'scrobr' && uri.host.isNotEmpty) uri.host,
    ...uri.pathSegments,
  ].where((segment) => segment.isNotEmpty).toList(growable: false);
  if (segments.length < 2) return null;

  final kind = segments[0].toLowerCase();
  if (kind != 'movie' && kind != 'show' && kind != 'tv' && kind != 'series') {
    return null;
  }
  final numeric = RegExp(r'^\d+').firstMatch(segments[1])?.group(0);
  final id = int.tryParse(numeric ?? '');
  if (id == null || id <= 0) return null;
  return DeepLinkTarget(tmdbId: id, isShow: kind != 'movie');
}
