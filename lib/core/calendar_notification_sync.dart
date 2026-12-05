import 'dart:async';

import 'package:flutter/foundation.dart';

import 'app_state.dart';
import 'calendar_notification_plan.dart';
import 'calendar_notifications.dart';
import 'following_calendar.dart';
import 'format.dart';

Future<void>? _fetchInFlight;
String? _lastSignature;
DateTime? _lastSyncAt;

/// Pulls the complete merged calendar (server rows plus followed titles the
/// server omits) and hands a 14-day plan to the native scheduler.
///
/// Called on app start, after the calendar screen loads and when the user
/// changes notification settings. Native polling covers the case where the app
/// stays closed; this path is what adds followed-only movies and shows.
Future<void> syncCalendarNotificationsForApp(
  AppState app, {
  List<Map<String, dynamic>>? entries,
  bool force = false,
  bool replace = true,
}) async {
  if (!app.calendarNotifications &&
      defaultTargetPlatform != TargetPlatform.iOS) {
    CalendarNotificationDebugLog.add('sync', 'skipped (notifications off)');
    return;
  }
  if (!app.isLoggedIn || !app.hasServer) {
    CalendarNotificationDebugLog.add('sync', 'skipped (no session)');
    return;
  }

  List<Map<String, dynamic>> calendarEntries;
  if (entries != null) {
    calendarEntries = entries;
  } else {
    final inFlight = _fetchInFlight;
    if (inFlight != null) {
      await inFlight;
      return;
    }
    final future = _fetchMergedCalendar(app);
    _fetchInFlight = future;
    try {
      final fetched = await future;
      calendarEntries = fetched.entries;
      // If followed-show details failed, keep previously stored app rows
      // instead of treating the incomplete list as authoritative.
      replace = replace && fetched.complete;
    } catch (error) {
      CalendarNotificationDebugLog.add(
        'sync',
        'fetch failed: $error',
        level: 'ERROR',
      );
      return;
    } finally {
      _fetchInFlight = null;
    }
  }

  // Notifications always use the phone's current time zone. Scrob's
  // date-only air dates become 09:00 local; exact UTC air times are converted
  // to the same local clock by the native scheduler.
  final now = DateTime.now();
  final planned = upcomingCalendarNotificationEntries(
    calendarEntries,
    now: now,
    fallbackMinutes: app.calendarNotificationMinutes,
  );

  final signature = [
    app.currentAccountKey,
    ...planned.map(
      (entry) =>
          '${entry.key}@${entry.effectiveAt(app.calendarNotificationMinutes).millisecondsSinceEpoch}',
    ),
  ].join('|');
  final lastAt = _lastSyncAt;
  if (!force &&
      signature == _lastSignature &&
      lastAt != null &&
      DateTime.now().difference(lastAt) < const Duration(minutes: 2)) {
    CalendarNotificationDebugLog.add('sync', 'unchanged (${planned.length})');
    return;
  }

  try {
    final summary = await CalendarNotifications.syncEntries(
      planned.map((entry) => entry.toPayload()).toList(),
      replace: replace,
    );
    _lastSignature = signature;
    _lastSyncAt = DateTime.now();
    CalendarNotificationDebugLog.add(
      'sync',
      'plan=${planned.length} scheduled=${summary['scheduled'] ?? 0}',
    );
  } catch (error) {
    CalendarNotificationDebugLog.add(
      'sync',
      'native sync failed: $error',
      level: 'ERROR',
    );
  }
}

class _MergedCalendar {
  const _MergedCalendar(this.entries, {required this.complete});

  final List<Map<String, dynamic>> entries;
  final bool complete;
}

Future<_MergedCalendar> _fetchMergedCalendar(AppState app) async {
  var followedComplete = true;
  final followedFuture = followedCalendarEntries(app, days: app.calendarDays)
      .catchError((Object error) {
        followedComplete = false;
        CalendarNotificationDebugLog.add(
          'following',
          'followed calendar failed: $error',
          level: 'WARN',
        );
        return <Map<String, dynamic>>[];
      });

  final data = asMap(await app.get('/calendar', {'days': app.calendarDays}));
  final server = asMap(data['calendar']).maps('entries');
  final followed = await followedFuture;
  return _MergedCalendar(
    mergeCalendarNotificationSources(server: server, followed: followed),
    complete: followedComplete,
  );
}
