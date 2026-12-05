import '../l10n/strings.dart';

/// Cleartext HTTP is only accepted for local/LAN servers. The OS still permits
/// cleartext for the app (self-hosted setups need it), so the app enforces the
/// narrower policy before it will save or contact a server URL.
bool isPrivateHttpHost(String value) {
  final uri = Uri.tryParse(value.trim());
  if (uri == null || uri.host.isEmpty) return false;
  if (uri.scheme != 'http') return true;
  final host = uri.host.toLowerCase();

  if (host == 'localhost' ||
      host == '127.0.0.1' ||
      host == '10.0.2.2' ||
      host.endsWith('.local') ||
      !host.contains('.') && !host.contains(':')) {
    return true;
  }

  final ipv4 = RegExp(r'^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$')
      .firstMatch(host);
  if (ipv4 != null) {
    final parts = [for (var i = 1; i <= 4; i++) int.parse(ipv4.group(i)!)];
    if (parts.any((part) => part > 255)) return false;
    return parts[0] == 10 ||
        parts[0] == 127 ||
        (parts[0] == 172 && parts[1] >= 16 && parts[1] <= 31) ||
        (parts[0] == 192 && parts[1] == 168) ||
        (parts[0] == 169 && parts[1] == 254);
  }

  if (host == '::1' ||
      host.startsWith('fc') ||
      host.startsWith('fd') ||
      host.startsWith('fe8') ||
      host.startsWith('fe9') ||
      host.startsWith('fea') ||
      host.startsWith('feb')) {
    return true;
  }
  return false;
}

String? insecureServerHint(String value) {
  final text = value.trim().toLowerCase();
  if (!text.startsWith('http://')) return null;
  return tr(
    "HTTP is not encrypted. Use HTTPS for a public server; plain HTTP is only accepted for localhost, .local and private LAN addresses.",
  );
}
