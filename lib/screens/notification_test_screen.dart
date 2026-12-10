import 'dart:async';

import 'package:flutter/services.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:share_plus/share_plus.dart';

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/calendar_notification_plan.dart';
import '../core/calendar_notification_sync.dart';
import '../core/calendar_notifications.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';

/// Developer-facing test lab for release notifications.
///
/// Everything here goes through the same native scheduler and alarm receiver
/// as a real release, so a passing test means the production path works.
class NotificationTestScreen extends StatefulWidget {
  const NotificationTestScreen({super.key});

  @override
  State<NotificationTestScreen> createState() => _NotificationTestScreenState();
}

class _NotificationTestScreenState extends State<NotificationTestScreen> {
  CalendarNotificationStatus _status = CalendarNotificationStatus.empty();
  List<CalendarScheduledNotification> _scheduled =
      const <CalendarScheduledNotification>[];
  String _logs = '';
  bool _loading = true;
  bool _refreshing = false;
  bool _busy = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    unawaited(_refresh());
    _timer = Timer.periodic(
      const Duration(seconds: 5),
      (_) => unawaited(_refresh(silent: true)),
    );
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  Future<void> _refresh({bool silent = false}) async {
    if (_refreshing) return;
    _refreshing = true;
    try {
      final status = await CalendarNotifications.status();
      final scheduled = await CalendarNotifications.scheduled();
      final logs = await CalendarNotifications.combinedLogs();
      if (!mounted) return;
      setState(() {
        _status = status;
        _scheduled = scheduled;
        _logs = logs;
        _loading = false;
      });
    } catch (error) {
      CalendarNotificationDebugLog.add(
        'test-lab',
        'refresh failed: $error',
        level: 'ERROR',
      );
    } finally {
      _refreshing = false;
      if (mounted && !silent && _loading) setState(() => _loading = false);
    }
  }

  Future<void> _act(String label, Future<void> Function() action) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await action();
      _snack(tr("{0} done", [label]));
    } catch (error) {
      _snack('$label failed: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
      await _refresh();
    }
  }

  Future<void> _sendNow(String mediaType) async {
    final movie = mediaType == 'movie';
    final posted = await CalendarNotifications.testNow(
      mediaType: mediaType,
      title: movie ? tr("Test movie") : tr("Test show"),
      subtitle: movie ? tr("Movie release") : tr("S01E01 · Test episode"),
    );
    if (!mounted) return;
    _snack(
      posted
          ? tr("Test notification posted")
          : tr(
              "Could not post. Check the notification permission and channel.",
            ),
    );
    await _refresh();
  }

  Future<void> _scheduleTest(String mediaType, int seconds) async {
    final movie = mediaType == 'movie';
    final at = await CalendarNotifications.scheduleTest(
      mediaType: mediaType,
      title: movie ? tr("Test movie") : tr("Test show"),
      subtitle: movie ? tr("Movie release") : tr("S01E01 · Test episode"),
      delaySeconds: seconds,
    );
    if (!mounted) return;
    _snack(
      at == null
          ? tr("Could not schedule the test alarm")
          : tr("Test alarm set for {0}", [_clock(at)]),
    );
    await _refresh();
  }

  Future<void> _pickTime() async {
    final app = ScrobScope.of(context);
    final initial = TimeOfDay(
      hour: app.calendarNotificationMinutes ~/ 60,
      minute: app.calendarNotificationMinutes % 60,
    );
    final picked = await showTimePicker(context: context, initialTime: initial);
    if (picked == null) return;
    await _act(
      tr("Release time"),
      () =>
          app.setCalendarNotificationMinutes(picked.hour * 60 + picked.minute),
    );
  }

  Future<void> _copyLogs() async {
    final text = _diagnosticText();
    await Clipboard.setData(ClipboardData(text: text));
    if (mounted) _snack(tr("Debug log copied to clipboard"));
  }

  Future<void> _shareLogs() async {
    final text = _diagnosticText();
    await SharePlus.instance.share(
      ShareParams(
        text: text,
        subject: tr("Scrobr release notification debug log"),
        sharePositionOrigin: Rect.fromLTWH(
          0,
          0,
          MediaQuery.sizeOf(context).width,
          1,
        ),
      ),
    );
  }

  String _diagnosticText() {
    final status = _status;
    final buffer = StringBuffer()
      ..writeln(tr("Scrobr calendar notification diagnostics"))
      ..writeln(tr("Generated: {0}", [DateTime.now().toIso8601String()]))
      ..writeln(tr("Feature enabled: {0}", [status.enabled]))
      ..writeln(
        tr("System notification permission: {0}", [status.permissionLabel]),
      )
      ..writeln(tr("Exact alarms: {0}", [status.exactAlarmLabel]))
      ..writeln(
        tr("Release time for date-only items: {0}", [
          formatCalendarNotificationTime(status.fallbackMinutes),
        ]),
      )
      ..writeln(
        tr("Exact episode times (TVmaze): {0}", [status.exactEpisodeTimes]),
      )
      ..writeln(tr("Time zone: {0}", [status.timeZone]))
      ..writeln(tr("Scheduled alarms: {0}", [status.scheduledCount]))
      ..writeln(tr("Channel importance: {0}", [status.channelImportanceLabel]))
      ..writeln(
        tr("Battery optimization ignored: {0}", [
          status.batteryOptimizationsIgnored,
        ]),
      )
      ..writeln(tr("Last sync: {0}", [_stamp(status.lastSyncAt)]))
      ..writeln(tr("Sign-in required: {0}", [status.needsSignIn]))
      ..writeln(tr("Last error: {0}", [status.lastError ?? 'none']))
      ..writeln('--- log ---')
      ..writeln(_logs.isEmpty ? tr("(no entries)") : _logs);
    return buffer.toString();
  }

  void _snack(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  // Status timestamps are epoch milliseconds; Dart turns them into phone-local
  // DateTime values, which is exactly what Android's AlarmManager uses.
  String _stamp(DateTime? value) =>
      value == null ? 'never' : DateFormat('d MMM, HH:mm:ss').format(value);

  String _clock(DateTime value) => DateFormat('HH:mm:ss').format(value);

  String _relative(DateTime? at) {
    if (at == null) return '—';
    final diff = at.difference(DateTime.now());
    if (diff.isNegative) return 'past';
    if (diff.inDays > 0)
      return tr("in {0}d {1}h", [diff.inDays, diff.inHours % 24]);
    if (diff.inHours > 0)
      return tr("in {0}h {1}m", [diff.inHours, diff.inMinutes % 60]);
    if (diff.inMinutes > 0)
      return tr("in {0}m {1}s", [diff.inMinutes, diff.inSeconds % 60]);
    return tr("in {0}s", [diff.inSeconds]);
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Release notifications")),
        actions: [
          IconButton(
            tooltip: tr("Refresh"),
            onPressed: _refreshing ? null : () => _refresh(),
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
              children: [
                _statusCard(app),
                if (!_status.notificationsEnabled || !_status.permission) ...[
                  const SizedBox(height: 10),
                  _WarningCard(
                    icon: Icons.notifications_off_rounded,
                    text: tr(
                      "The system is blocking Scrobr notifications. Enable them in system settings, then run a test again.",
                    ),
                    actionLabel: tr("Open notification settings"),
                    onAction: CalendarNotifications.openNotificationSettings,
                  ),
                ],
                if (_status.needsSignIn) ...[
                  const SizedBox(height: 10),
                  _WarningCard(
                    icon: Icons.lock_clock_rounded,
                    text: tr(
                      "Calendar notifications stopped because the session expired. Sign in again to resume the background refresh.",
                    ),
                    actionLabel: tr("Back to settings"),
                    onAction: () async => Navigator.pop(context),
                  ),
                ],
                if (_status.exactAlarmRequired &&
                    !_status.exactAlarmAllowed) ...[
                  const SizedBox(height: 10),
                  _WarningCard(
                    icon: Icons.alarm_off_rounded,
                    text: tr(
                      "Exact alarms are not allowed. Alerts still arrive, but Android may delay them.",
                    ),
                    actionLabel: tr("Allow exact alarms"),
                    onAction: CalendarNotifications.requestExactAlarmPermission,
                  ),
                ],
                const SizedBox(height: 18),
                _section(tr("Test alerts")),
                _card(
                  children: [
                    Padding(
                      padding: EdgeInsets.fromLTRB(14, 12, 14, 0),
                      child: Text(
                        tr(
                          "These use the real alarm, receiver and notification path. “Now” posts immediately; the others schedule a one-off exact alarm.",
                        ),
                        style: TextStyle(
                          fontSize: 12,
                          color: kMuted,
                          height: 1.4,
                        ),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.all(12),
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          FilledButton.icon(
                            onPressed: _busy ? null : () => _sendNow('episode'),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: Text(tr("Episode now")),
                          ),
                          FilledButton.icon(
                            onPressed: _busy ? null : () => _sendNow('movie'),
                            icon: const Icon(
                              Icons.play_arrow_rounded,
                              size: 18,
                            ),
                            label: Text(tr("Movie now")),
                          ),
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _scheduleTest('episode', 10),
                            child: Text(tr("Episode +10s")),
                          ),
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _scheduleTest('movie', 10),
                            child: Text(tr("Movie +10s")),
                          ),
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _scheduleTest('episode', 60),
                            child: Text(tr("Episode +60s")),
                          ),
                          OutlinedButton(
                            onPressed: _busy
                                ? null
                                : () => _scheduleTest('movie', 60),
                            child: Text(tr("Movie +60s")),
                          ),
                        ],
                      ),
                    ),
                    const Divider(height: 1),
                    ListTile(
                      leading: const Icon(Icons.sync_rounded),
                      title: Text(tr("Run background sync now")),
                      subtitle: Text(
                        tr("Queues the six-hour calendar refresh immediately"),
                      ),
                      trailing: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: _busy
                          ? null
                          : () => _act(tr("Background sync"), () async {
                              await CalendarNotifications.runSyncNow();
                            }),
                    ),
                    ListTile(
                      leading: const Icon(Icons.event_repeat_rounded),
                      title: Text(tr("Sync app calendar")),
                      subtitle: Text(
                        tr(
                          "Fetches followed movies/shows and hands them to the native scheduler",
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _busy
                          ? null
                          : () => _act(
                              tr("App calendar sync"),
                              () => syncCalendarNotificationsForApp(
                                app,
                                force: true,
                              ),
                            ),
                    ),
                    ListTile(
                      leading: const Icon(Icons.delete_sweep_outlined),
                      title: Text(tr("Cancel scheduled test alerts")),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _busy
                          ? null
                          : () => _act(
                              tr("Cancel test alerts"),
                              CalendarNotifications.cancelTests,
                            ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _section(tr("Timing")),
                _card(
                  children: [
                    ListTile(
                      leading: const Icon(Icons.schedule_rounded),
                      title: Text(tr("Release time for date-only items")),
                      subtitle: Text(
                        tr(
                          "{0} on the release date · movies and episodes without a known air time",
                          [
                            formatCalendarNotificationTime(
                              app.calendarNotificationMinutes,
                            ),
                          ],
                        ),
                      ),
                      trailing: const Icon(Icons.chevron_right_rounded),
                      onTap: _busy ? null : _pickTime,
                    ),
                    SwitchListTile(
                      title: Text(tr("Exact episode air times")),
                      subtitle: Text(
                        tr(
                          "Uses TVmaze’s public schedule. No account or API key is needed; only the show’s TVDB id is looked up.",
                        ),
                      ),
                      value: app.calendarExactTimes,
                      onChanged: _busy
                          ? null
                          : (value) => _act(
                              tr("Exact episode times"),
                              () => app.setCalendarExactTimes(value),
                            ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(16, 0, 16, 14),
                      child: Text(
                        tr(
                          "Alerts always use the phone’s current time zone. Settings → Time zone only changes how dates are displayed; exact UTC air times are converted to the phone clock automatically.",
                        ),
                        style: TextStyle(
                          fontSize: 11,
                          color: kMuted,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _section(tr("Scheduled alarms")),
                _card(
                  children: _scheduled.isEmpty
                      ? [
                          Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              tr(
                                "No alarms scheduled. Enable the feature or run “Sync app calendar”.",
                              ),
                              style: TextStyle(fontSize: 12, color: kMuted),
                            ),
                          ),
                        ]
                      : _scheduled
                            .map(
                              (item) => ListTile(
                                dense: true,
                                leading: Icon(
                                  item.exact
                                      ? Icons.bolt_rounded
                                      : Icons.schedule_rounded,
                                  color: item.exact ? kAccent : kMuted,
                                ),
                                title: Text(
                                  item.title.isEmpty ? item.key : item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${item.subtitle} · ${_stamp(item.at)} · '
                                  '${_relative(item.at)}'
                                  '${item.source == 'test' ? tr(" · TEST") : ''}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                ),
                const SizedBox(height: 18),
                _section(tr("Next real releases")),
                _card(
                  children: _status.upcoming.isEmpty
                      ? [
                          Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              tr(
                                "Nothing upcoming in the next two weeks. The calendar must contain episodes or followed movies first.",
                              ),
                              style: TextStyle(fontSize: 12, color: kMuted),
                            ),
                          ),
                        ]
                      : _status.upcoming
                            .map(
                              (item) => ListTile(
                                dense: true,
                                leading: Icon(
                                  item.exact
                                      ? Icons.bolt_rounded
                                      : Icons.calendar_today_rounded,
                                  color: item.exact ? kAccent : kMuted,
                                ),
                                title: Text(
                                  item.title.isEmpty ? item.key : item.title,
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                subtitle: Text(
                                  '${item.subtitle} · ${_stamp(item.at)} · '
                                  '${_relative(item.at)}'
                                  '${item.exact ? tr(" · exact") : tr(" · date fallback")}',
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                            )
                            .toList(),
                ),
                const SizedBox(height: 18),
                Row(
                  children: [
                    Expanded(child: _section(tr("Debug log"))),
                    TextButton.icon(
                      onPressed: _copyLogs,
                      icon: const Icon(Icons.copy_rounded, size: 16),
                      label: Text(tr("Copy")),
                    ),
                    IconButton(
                      tooltip: tr("Share log"),
                      onPressed: _shareLogs,
                      icon: const Icon(Icons.ios_share_rounded, size: 18),
                    ),
                    IconButton(
                      tooltip: tr("Clear log"),
                      onPressed: () => _act(
                        tr("Clear log"),
                        CalendarNotifications.clearLogs,
                      ),
                      icon: const Icon(Icons.delete_outline_rounded, size: 18),
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: panelDecoration(),
                  constraints: const BoxConstraints(maxHeight: 320),
                  child: SingleChildScrollView(
                    child: SelectableText(
                      _logs.isEmpty ? tr("No log entries yet.") : _logs,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 10.5,
                        height: 1.45,
                        color: kBody,
                      ),
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _statusCard(AppState app) {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 14, 14, 4),
      decoration: panelDecoration(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                _status.permission && _status.enabled
                    ? Icons.notifications_active_rounded
                    : Icons.notifications_none_rounded,
                color: _status.permission && _status.enabled ? kAccent : kMuted,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  tr("Calendar releases"),
                  style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
                ),
              ),
              Switch(
                value: app.calendarNotifications,
                onChanged: _busy
                    ? null
                    : (value) => _act(
                        value
                            ? tr("Calendar notifications on")
                            : tr("Calendar notifications off"),
                        () async {
                          final granted = await app.setCalendarNotifications(
                            value,
                          );
                          if (value && !granted) {
                            _snack(
                              tr(
                                "Enabled, but the system has not granted the notification permission.",
                              ),
                            );
                          }
                          if (value) {
                            await syncCalendarNotificationsForApp(
                              app,
                              force: true,
                            );
                          }
                        },
                      ),
              ),
            ],
          ),
          const SizedBox(height: 2),
          _info(tr("Notification permission"), _status.permissionLabel),
          _info(tr("Exact alarms"), _status.exactAlarmLabel),
          _info(tr("Channel"), _status.channelImportanceLabel),
          _info(tr("Time zone"), _status.timeZone),
          _info(tr("Scheduled"), '${_status.scheduledCount}'),
          _info(tr("Last background sync"), _stamp(_status.lastSyncAt)),
          _info(tr("Last error"), _status.lastError ?? 'none'),
          if (!_status.batteryOptimizationsIgnored)
            Padding(
              padding: EdgeInsets.only(top: 6, bottom: 8),
              child: Text(
                tr(
                  "Battery optimization is on. Some Android builds delay exact alarms; the test log records whether a late alarm fired.",
                ),
                style: TextStyle(fontSize: 11, color: kMuted, height: 1.4),
              ),
            ),
        ],
      ),
    );
  }

  Widget _info(String label, String value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 150,
            child: Text(
              label,
              style: const TextStyle(fontSize: 12, color: kMuted),
            ),
          ),
          Expanded(
            child: Text(
              value,
              style: const TextStyle(fontSize: 12, color: kText),
            ),
          ),
        ],
      ),
    );
  }

  Widget _section(String title) {
    return Padding(
      padding: const EdgeInsets.only(left: 2, bottom: 8),
      child: Text(
        title.toUpperCase(),
        style: const TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w800,
          letterSpacing: 1.2,
          color: kMuted,
        ),
      ),
    );
  }

  Widget _card({required List<Widget> children}) {
    return Container(
      decoration: panelDecoration(),
      clipBehavior: Clip.antiAlias,
      child: Column(children: children),
    );
  }
}

class _WarningCard extends StatelessWidget {
  const _WarningCard({
    required this.icon,
    required this.text,
    required this.actionLabel,
    required this.onAction,
  });

  final IconData icon;
  final String text;
  final String actionLabel;
  final Future<void> Function() onAction;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      decoration: BoxDecoration(
        color: kDanger.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(kRadius),
        border: Border.all(color: kDanger.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 18, color: kDanger),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  text,
                  style: const TextStyle(fontSize: 12, height: 1.4),
                ),
              ),
            ],
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(onPressed: onAction, child: Text(actionLabel)),
          ),
        ],
      ),
    );
  }
}
