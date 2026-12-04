import 'package:flutter/services.dart';

/// Credentials are kept in Android's EncryptedSharedPreferences, not the
/// plain Flutter prefs file. The native worker reads the same store directly.
class SecureStore {
  static const MethodChannel _channel = MethodChannel('com.dw.scrobr/secure');

  static Future<String?> read(String key) async {
    try {
      return await _channel.invokeMethod<String>('get', {'key': key});
    } on MissingPluginException {
      return null;
    } on PlatformException {
      return null;
    }
  }

  static Future<bool> write(String key, String? value) async {
    try {
      if (value == null || value.isEmpty) {
        await _channel.invokeMethod<void>('remove', {'key': key});
      } else {
        await _channel.invokeMethod<void>('set', {
          'key': key,
          'value': value,
        });
      }
      return true;
    } on MissingPluginException {
      // Non-Android/tests: the in-memory session still works.
      return false;
    } on PlatformException {
      // A locked keystore must not crash the app; the session stays in memory.
      return false;
    }
  }

  static Future<bool> delete(String key) => write(key, null);
}
