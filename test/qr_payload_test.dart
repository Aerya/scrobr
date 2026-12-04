import 'package:flutter_test/flutter_test.dart';
import 'package:scrobr/screens/qr_scan_screen.dart';

void main() {
  test('parses server URL, API key and JSON payloads', () {
    expect(
      parseQrPayload('https://scrob.example.com').server,
      'https://scrob.example.com',
    );
    expect(parseQrPayload('https://scrob.example.com').apiKey, isNull);
    expect(
      parseQrPayload('abcdef0123456789abcdef').apiKey,
      'abcdef0123456789abcdef',
    );
    final json = parseQrPayload(
      '{"server":"https://scrob.example.com","api_key":"key-123"}',
    );
    expect(json.server, 'https://scrob.example.com');
    expect(json.apiKey, 'key-123');
  });

  test('ignores empty and unrelated text', () {
    expect(parseQrPayload('').server, isNull);
    expect(parseQrPayload('hello world').server, isNull);
  });
}
