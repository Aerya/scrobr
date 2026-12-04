import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:scrobr/core/api.dart';

void main() {
  test('GET retries once on a transient 503', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      client: MockClient((request) async {
        calls++;
        if (calls == 1) {
          return http.Response('busy', 503);
        }
        return http.Response(jsonEncode({'ok': true}), 200);
      }),
    );

    final result = await client.get('/media');
    expect(result, {'ok': true});
    expect(calls, 2);
  });

  test('GET does not retry a 401', () async {
    var calls = 0;
    final client = ApiClient(
      baseUrl: 'https://example.test/api/proxy',
      client: MockClient((request) async {
        calls++;
        return http.Response('unauthorized', 401);
      }),
    );

    await expectLater(client.get('/auth/me'), throwsA(isA<ApiException>()));
    expect(calls, 1);
  });
}
