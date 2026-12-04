import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/core/server_security.dart';

void main() {
  test('plain HTTP is allowed only on loopback and LAN hosts', () {
    expect(isPrivateHttpHost('http://localhost:8000'), isTrue);
    expect(isPrivateHttpHost('http://127.0.0.1:8000'), isTrue);
    expect(isPrivateHttpHost('http://10.0.2.2:8000'), isTrue);
    expect(isPrivateHttpHost('http://192.168.1.25:8000'), isTrue);
    expect(isPrivateHttpHost('http://172.20.0.4'), isTrue);
    expect(isPrivateHttpHost('http://scrob.local'), isTrue);
    expect(isPrivateHttpHost('http://scrob'), isTrue);
    expect(isPrivateHttpHost('http://example.com'), isFalse);
    expect(isPrivateHttpHost('http://8.8.8.8'), isFalse);
  });

  test('HTTPS and malformed URLs are not rejected as cleartext', () {
    expect(isPrivateHttpHost('https://example.com'), isTrue);
    expect(isPrivateHttpHost('not a url'), isFalse);
    expect(insecureServerHint('https://example.com'), isNull);
    expect(insecureServerHint('http://example.com'), isNotNull);
  });
}
