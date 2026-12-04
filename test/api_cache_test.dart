import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/api_cache.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('caches and expires responses per account', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final cache = ApiCache(prefs, 'server|1');

    await cache.store('/media|{}', {
      'results': [1, 2],
    });
    final hit = cache.lookup('/media|{}', const Duration(minutes: 5));
    expect(hit?.data, {
      'results': [1, 2],
    });

    expect(cache.lookup('/media|{}', Duration.zero), isNull);
  });

  test('clear removes persisted cache entries', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final cache = ApiCache(prefs, 'server|1');
    await cache.store('/lists|{}', [1]);
    cache.clear();
    expect(cache.lookup('/lists|{}', const Duration(minutes: 5)), isNull);
  });
}
