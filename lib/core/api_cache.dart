import 'dart:async';
import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import 'format.dart';
import 'logging.dart';

class ApiCacheEntry {
  const ApiCacheEntry(this.data, this.at);

  final dynamic data;
  final DateTime at;
}

/// Small TTL response cache with an optional persisted copy. Kept separate
/// from AppState so cache behavior is unit-testable and account-scoped.
class ApiCache {
  ApiCache(this._prefs, this._accountKey);

  final SharedPreferences _prefs;
  final String _accountKey;
  final Map<String, ApiCacheEntry> _memory = {};
  static const _limit = 64;

  ApiCacheEntry? lookup(String key, Duration ttl) {
    final cached = _memory[key];
    if (cached != null && DateTime.now().difference(cached.at) < ttl) {
      return cached;
    }
    final raw = _prefs.getString(_persistedKey(key));
    if (raw == null || raw.isEmpty) return null;
    try {
      final stored = asMap(jsonDecode(raw));
      final at = DateTime.fromMillisecondsSinceEpoch(asInt(stored['at']) ?? 0);
      if (DateTime.now().difference(at) >= ttl) return null;
      final entry = ApiCacheEntry(stored['data'], at);
      _memory[key] = entry;
      return entry;
    } catch (error, stack) {
      logError(error, stack, 'api-cache');
      return null;
    }
  }

  Future<void> store(String key, dynamic data) async {
    final now = DateTime.now();
    if (_memory.length >= _limit) _memory.remove(_memory.keys.first);
    _memory[key] = ApiCacheEntry(data, now);
    try {
      await _prefs.setString(
        _persistedKey(key),
        jsonEncode({'at': now.millisecondsSinceEpoch, 'data': data}),
      );
    } catch (error, stack) {
      logError(error, stack, 'api-cache');
    }
  }

  void clear() {
    _memory.clear();
    for (final key in _prefs.getKeys().toList()) {
      if (key.startsWith('scrobr_get_cache:')) {
        unawaited(_prefs.remove(key));
      }
    }
  }

  String _persistedKey(String key) => 'scrobr_get_cache:$_accountKey:$key';
}
