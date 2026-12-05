import '../l10n/strings.dart';

import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';

import 'calendar_notification_plan.dart';
import 'format.dart';

/// One scheduled release alarm as reported by the native scheduler.
class CalendarScheduledNotification {
  const CalendarScheduledNotification({
    required this.key,
    required this.title,
    required this.subtitle,
    required this.at,
    required this.exact,
    required this.source,
  });

  final String key;
  final String title;
  final String subtitle;
  final DateTime? at;
  final bool exact;
  final String source;

  factory CalendarScheduledNotification.fromMap(Map<String, dynamic> map) {
    final millis = asInt(map['at']);
    return CalendarScheduledNotification(
      key: map.s('key') ?? '',
      title: map.s('title') ?? '',
      subtitle: map.s('subtitle') ?? '',
      at: millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis),
      exact: asBool(map['exact']),
      source: map.s('source') ?? '',
    );
  }
}

/// Snapshot of the native notification feature, used by the test lab.
class CalendarNotificationStatus {
  const CalendarNotificationStatus({
    required this.enabled,
    required this.permission,
    required this.notificationsEnabled,
    required this.exactAlarmRequired,
    required this.exactAlarmAllowed,
    required this.fallbackMinutes,
    required this.exactEpisodeTimes,
    required this.timeZone,
    required this.scheduledCount,
    required this.lastSyncAt,
    required this.lastError,
    required this.needsSignIn,
    required this.upcoming,
    required this.channelImportance,
    required this.batteryOptimizationsIgnored,
    required this.now,
  });

  final bool enabled;
  final bool permission;
  final bool notificationsEnabled;
  final bool exactAlarmRequired;
  final bool exactAlarmAllowed;
  final int fallbackMinutes;
  final bool exactEpisodeTimes;
  final String timeZone;
  final int scheduledCount;
  final DateTime? lastSyncAt;
  final String? lastError;
  final bool needsSignIn;
  final List<CalendarScheduledNotification> upcoming;
  final int channelImportance;
  final bool batteryOptimizationsIgnored;
  final DateTime now;

  factory CalendarNotificationStatus.fromMap(Map<String, dynamic> map) {
    final lastSync = asInt(map['last_sync_at']);
    final now = asInt(map['now']);
    return CalendarNotificationStatus(
      enabled: asBool(map['enabled']),
      permission: asBool(map['permission']),
      notificationsEnabled: asBool(map['notifications_enabled']),
      exactAlarmRequired: asBool(map['exact_alarm_required']),
      exactAlarmAllowed: asBool(map['exact_alarm_allowed']),
      fallbackMinutes:
          asInt(map['fallback_minutes']) ?? defaultCalendarNotificationMinutes,
      exactEpisodeTimes: asBool(map['exact_episode_times']),
      timeZone: map.s('time_zone') ?? tr("Unknown"),
      scheduledCount: asInt(map['scheduled_count']) ?? 0,
      lastSyncAt: lastSync == null
          ? null
          : DateTime.fromMillisecondsSinceEpoch(lastSync),
      lastError: map.s('last_error'),
      needsSignIn: asBool(map['needs_sign_in']),
      upcoming: asMaps(map['upcoming'])
          .map(CalendarScheduledNotification.fromMap)
          .toList(),
      channelImportance: asInt(map['channel_importance']) ?? 0,
      batteryOptimizationsIgnored: asBool(map['battery_optimizations_ignored']),
      now: now == null
          ? DateTime.now()
          : DateTime.fromMillisecondsSinceEpoch(now),
    );
  }

  factory CalendarNotificationStatus.empty() => CalendarNotificationStatus(
    enabled: false,
    permission: false,
    notificationsEnabled: false,
    exactAlarmRequired: false,
    exactAlarmAllowed: false,
    fallbackMinutes: defaultCalendarNotificationMinutes,
    exactEpisodeTimes: true,
    timeZone: tr("Unknown"),
    scheduledCount: 0,
    lastSyncAt: null,
    lastError: null,
    needsSignIn: false,
    upcoming: const [],
    channelImportance: 0,
    batteryOptimizationsIgnored: false,
    now: DateTime.now(),
  );

  String get permissionLabel {
    if (permission && notificationsEnabled) return tr("Allowed");
    if (!notificationsEnabled) return tr("Blocked for this app");
    return tr("Not granted");
  }

  String get exactAlarmLabel {
    if (!exactAlarmRequired) {
      return defaultTargetPlatform == TargetPlatform.iOS
          ? tr("Managed by iOS")
          : tr("Not needed on this Android version");
    }
    return exactAlarmAllowed
        ? tr("Allowed")
        : tr("Not allowed — alarms may be late");
  }

  String get channelImportanceLabel => switch (channelImportance) {
    0 => tr("None (channel off)"),
    1 => tr("Min"),
    2 => tr("Low"),
    3 => tr("Default"),
    4 => tr("High"),
    _ => '$channelImportance',
  };
}

/// In-app copy of the Dart-side notification actions. Native events are kept
/// in their own ring buffer; the test lab combines both.
class CalendarNotificationDebugLog {
  static const int maxLines = 300;
  static final List<String> _lines = <String>[];

  static List<String> get lines => List<String>.unmodifiable(_lines);

  static void add(String tag, Object? message, {String level = 'INFO'}) {
    final text = '$message'.replaceAll('\n', ' ').trim();
    final clipped = text.length > 400 ? '${text.substring(0, 400)}…' : text;
    _lines.add(
      '${DateTime.now().toIso8601String()} | $level | dart | $tag | $clipped',
    );
    if (_lines.length > maxLines) {
      _lines.removeRange(0, _lines.length - maxLines);
    }
  }

  static void clear() => _lines.clear();
}

/// Bridge to the native release-notification scheduler, alarm receiver and
/// debug log. Everything here is a no-op with a clear log entry on platforms
/// without the Android implementation.
class CalendarNotifications {
  static const MethodChannel _channel = MethodChannel(
    'com.dw.scrobr/notifications',
  );

  static Future<T?> _invoke<T>(String method, [Object? arguments]) async {
    try {
      return await _channel.invokeMethod<T>(method, arguments);
    } on PlatformException catch (error) {
      CalendarNotificationDebugLog.add(
        'channel',
        '$method failed: ${error.code} ${error.message}',
        level: 'ERROR',
      );
      return null;
    } on MissingPluginException {
      CalendarNotificationDebugLog.add(
        'channel',
        tr("{0} is unavailable on this platform", [method]),
        level: 'WARN',
      );
      return null;
    }
  }

  static Future<void> setLanguage(String language) async {
    await _invoke<void>('setLanguage', {'language': language});
  }

  static Future<bool> setEnabled(bool enabled) async {
    CalendarNotificationDebugLog.add('setEnabled', enabled);
    final granted = await _invoke<bool>('setEnabled', {'enabled': enabled});
    return granted ?? false;
  }

  static Future<bool> permission() async =>
      await _invoke<bool>('permission') ?? false;

  static Future<bool> exactAlarmPermission() async =>
      await _invoke<bool>('exactAlarmPermission') ?? false;

  static Future<void> requestExactAlarmPermission() async {
    CalendarNotificationDebugLog.add('exactAlarm', 'request');
    await _invoke<void>('requestExactAlarmPermission');
  }

  static Future<void> openNotificationSettings() async {
    await _invoke<void>('openNotificationSettings');
  }

  static Future<CalendarNotificationStatus> status() async {
    final map = await _invoke<Map<dynamic, dynamic>>('status');
    if (map == null) return CalendarNotificationStatus.empty();
    return CalendarNotificationStatus.fromMap(asMap(map));
  }

  static Future<List<CalendarScheduledNotification>> scheduled() async {
    final raw = await _invoke<List<dynamic>>('scheduled');
    return asMaps(raw).map(CalendarScheduledNotification.fromMap).toList();
  }

  /// Pushes the merged app calendar to the native store and reschedules exact
  /// alarms. Returns a small summary for logging.
  static Future<Map<String, dynamic>> syncEntries(
    List<Map<String, dynamic>> entries, {
    bool replace = true,
  }) async {
    CalendarNotificationDebugLog.add(
      'syncEntries',
      '${entries.length} entries replace=$replace',
    );
    final result = await _invoke<Map<dynamic, dynamic>>('syncEntries', {
      'entries': entries,
      'replace': replace,
    });
    final summary = asMap(result);
    CalendarNotificationDebugLog.add(
      'syncEntries',
      'scheduled=${summary['scheduled']} total=${summary['total']} '
          'exact=${summary['exact']} fallback=${summary['fallback']}',
    );
    return summary;
  }

  static Future<bool> reschedule() async {
    final count = await _invoke<int>('reschedule');
    CalendarNotificationDebugLog.add('reschedule', 'scheduled=${count ?? 0}');
    return (count ?? 0) > 0;
  }

  static Future<bool> runSyncNow() async {
    CalendarNotificationDebugLog.add('runSyncNow', 'queued');
    return await _invoke<bool>('runSyncNow') ?? false;
  }

  static Future<bool> testNow({
    required String mediaType,
    required String title,
    required String subtitle,
  }) async {
    CalendarNotificationDebugLog.add(
      'testNow',
      '$mediaType · $title · $subtitle',
    );
    return await _invoke<bool>('testNow', {
          'media_type': mediaType,
          'title': title,
          'subtitle': subtitle,
        }) ??
        false;
  }

  static Future<DateTime?> scheduleTest({
    required String mediaType,
    required String title,
    required String subtitle,
    required int delaySeconds,
  }) async {
    CalendarNotificationDebugLog.add(
      'scheduleTest',
      '$mediaType in ${delaySeconds}s',
    );
    final millis = await _invoke<int>('scheduleTest', {
      'media_type': mediaType,
      'title': title,
      'subtitle': subtitle,
      'delay_seconds': delaySeconds,
    });
    return millis == null ? null : DateTime.fromMillisecondsSinceEpoch(millis);
  }

  static Future<void> cancelTests() async {
    CalendarNotificationDebugLog.add('cancelTests', 'request');
    await _invoke<void>('cancelTests');
  }

  static Future<String> logs() async => await _invoke<String>('logs') ?? '';

  static Future<void> clearLogs() async {
    CalendarNotificationDebugLog.clear();
    await _invoke<void>('clearLogs');
  }

  /// Native ring buffer followed by this session's Dart actions.
  static Future<String> combinedLogs() async {
    final native = await logs();
    final buffer = StringBuffer();
    if (native.trim().isNotEmpty) {
      buffer.writeln(native.trimRight());
    }
    if (CalendarNotificationDebugLog.lines.isNotEmpty) {
      if (buffer.isNotEmpty) buffer.writeln();
      buffer.writeln('--- app actions ---');
      buffer.writeln(CalendarNotificationDebugLog.lines.join('\n'));
    }
    return buffer.toString();
  }
}
