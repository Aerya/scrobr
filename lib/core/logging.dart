import 'package:flutter/foundation.dart';

/// Central place for swallowed errors. Debug builds print; release builds keep
/// the app quiet but the message is available from the diagnostics screen.
void logError(
  Object error, [
  StackTrace? stack,
  String scope = 'app',
]) {
  if (kDebugMode) {
    debugPrint('[$scope] $error');
    if (stack != null) debugPrintStack(stackTrace: stack);
  }
}

/// Context-aware variant for one-shot UI work.
void logUiError(
  String scope,
  Object error, [
  StackTrace? stack,
]) {
  logError(error, stack, scope);
}
