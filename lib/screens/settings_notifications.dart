part of 'settings_screen.dart';

mixin _SettingsNotificationTiles on State<SettingsScreen> {
  List<Widget> _notificationTiles(AppState app) {
    return [
      SwitchListTile(
        title: Text(tr("Calendar releases")),
        subtitle: Text(
          tr(
            "One alert per episode or movie on its release date. Date-only items alert at the time below in the phone’s time zone.",
          ),
        ),
        value: app.calendarNotifications,
        onChanged: (value) => _setCalendarNotifications(app, value),
      ),
      ListTile(
        leading: const Icon(Icons.schedule_rounded),
        title: Text(tr("Release time for date-only items")),
        subtitle: Text(
          tr("{0} on the release date · phone time zone", [
            formatCalendarNotificationTime(app.calendarNotificationMinutes),
          ]),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => _pickNotificationTime(app),
      ),
      SwitchListTile(
        title: Text(tr("Show releases")),
        subtitle: Text(tr("Episodes from followed shows")),
        value: app.notifyShows,
        onChanged: (value) => app.setNotifyShows(value),
      ),
      SwitchListTile(
        title: Text(tr("Movie releases")),
        subtitle: Text(tr("Movies from your followed/tracked list")),
        value: app.notifyMovies,
        onChanged: (value) => app.setNotifyMovies(value),
      ),
      SwitchListTile(
        title: Text(tr("Exact episode air times")),
        subtitle: Text(
          tr(
            "Looks up TVmaze’s public schedule (no key needed) and converts UTC air times to the phone’s local time",
          ),
        ),
        value: app.calendarExactTimes,
        onChanged: (value) => app.setCalendarExactTimes(value),
      ),
      ListTile(
        leading: const Icon(Icons.science_outlined),
        title: Text(tr("Notification test lab")),
        subtitle: Text(
          tr("Fire test releases, inspect scheduled alarms, copy debug logs"),
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: () => pushScreen(context, const NotificationTestScreen()),
      ),
    ];
  }

  Future<void> _setCalendarNotifications(AppState app, bool value) async {
    final granted = await app.setCalendarNotifications(value);
    if (!value || !mounted) return;
    unawaited(syncCalendarNotificationsForApp(app, force: true));
    if (!granted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              "Enabled, but the system has not allowed notifications. Use the test lab to check and fix the permission.",
            ),
          ),
        ),
      );
    }
  }

  Future<void> _pickNotificationTime(AppState app) async {
    final picked = await showTimePicker(
      context: context,
      initialTime: TimeOfDay(
        hour: app.calendarNotificationMinutes ~/ 60,
        minute: app.calendarNotificationMinutes % 60,
      ),
    );
    if (picked == null) return;
    await app.setCalendarNotificationMinutes(picked.hour * 60 + picked.minute);
  }
}
