import 'dart:async';

import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/calendar_notification_sync.dart';
import '../core/format.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/account_sheet.dart';
import '../widgets/common.dart';
import 'discover_screen.dart';
import 'history_screen.dart';
import 'home_screen.dart';
import 'library_screen.dart';
import 'profile_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key});

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  String _selected = 'home';
  final Set<String> _visited = {'home'};

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final app = ScrobScope.read(context);
      if (app.calendarNotifications) {
        // Keeps followed-only movies/shows and any changed dates in the
        // native schedule even when the user never opens the calendar tab.
        unawaited(syncCalendarNotificationsForApp(app));
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    final tabs = <_ShellTab>[
      _ShellTab(
        'home',
        const HomeScreen(),
        NavigationDestination(
          icon: Icon(Icons.home_outlined),
          selectedIcon: Icon(Icons.home_rounded),
          label: tr("Home"),
        ),
      ),
      _ShellTab(
        'discover',
        const DiscoverScreen(),
        NavigationDestination(
          icon: Icon(Icons.explore_outlined),
          selectedIcon: Icon(Icons.explore_rounded),
          label: tr("Discover"),
        ),
      ),
      if (app.showLibraryTab)
        _ShellTab(
          'library',
          const LibraryScreen(),
          NavigationDestination(
            icon: Icon(Icons.video_library_outlined),
            selectedIcon: Icon(Icons.video_library_rounded),
            label: tr("Library"),
          ),
        ),
      _ShellTab(
        'history',
        const HistoryScreen(),
        NavigationDestination(
          icon: Icon(Icons.history_rounded),
          selectedIcon: Icon(Icons.history_toggle_off_rounded),
          label: tr("History"),
        ),
      ),
      _ShellTab(
        'profile',
        const ProfileScreen(),
        NavigationDestination(
          icon: _profileIcon(app),
          selectedIcon: _profileIcon(app, selected: true),
          label: tr("Profile"),
          // The default label tooltip competes with our long-press gesture.
          tooltip: '',
        ),
      ),
    ];

    var index = tabs.indexWhere((tab) => tab.key == _selected);
    if (index < 0) index = 0;

    return PopScope(
      // Android back returns to Home first; only Home exits the app.
      canPop: _selected == 'home',
      onPopInvokedWithResult: (didPop, result) {
        if (didPop || _selected == 'home') return;
        setState(() => _selected = 'home');
      },
      child: Scaffold(
        body: Column(
          children: [
            if (app.watchPendingCount > 0 ||
                app.watchSyncError != null ||
                app.sessionError != null)
              _ConnectionBanner(app: app),
            Expanded(
              child: IndexedStack(
                key: ValueKey(app.currentAccountKey),
                index: index,
                children: [
                  for (final tab in tabs)
                    _visited.contains(tab.key)
                        ? tab.page
                        : const SizedBox.shrink(),
                ],
              ),
            ),
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: const BoxDecoration(
            border: Border(top: BorderSide(color: kBorder)),
          ),
          child: NavigationBar(
            selectedIndex: index,
            labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
            onDestinationSelected: (value) => setState(() {
              _selected = tabs[value].key;
              _visited.add(_selected);
            }),
            destinations: [for (final tab in tabs) tab.destination],
          ),
        ),
      ),
    );
  }

  Widget _profileIcon(AppState app, {bool selected = false}) {
    // `/auth/me` does not always include avatar_url, so fall back to the
    // stable profile-avatar endpoint when we know the user id.
    final avatarPath =
        app.me?.s('avatar_url') ??
        (app.userId == null ? null : '/profile/avatar/${app.userId}');
    final avatar = app.imageUrl(avatarPath);
    final picture = app.me == null
        ? Icon(selected ? Icons.person_rounded : Icons.person_outline_rounded)
        : UserAvatar(url: avatar, name: app.displayName, size: 26);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onLongPress: () => showAccountSwitcher(context),
      child: picture,
    );
  }
}

class _ConnectionBanner extends StatelessWidget {
  const _ConnectionBanner({required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final pending = app.watchPendingCount;
    final message = app.sessionError != null
        ? tr("Can't reach your server")
        : app.watchSyncError != null
        ? tr("Watch sync failed — retrying")
        : pending == 1
        ? tr("1 action queued")
        : tr("{0} actions queued", [pending]);
    return Material(
      color: kSurface,
      child: SafeArea(
        bottom: false,
        child: Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
          decoration: const BoxDecoration(
            border: Border(bottom: BorderSide(color: kBorder)),
          ),
          child: Row(
            children: [
              SizedBox(
                width: 14,
                height: 14,
                child: app.watchSyncing
                    ? const CircularProgressIndicator(strokeWidth: 2)
                    : Icon(
                        app.sessionError != null
                            ? Icons.cloud_off_rounded
                            : Icons.sync_rounded,
                        size: 14,
                        color: app.sessionError != null ? kDanger : kMuted,
                      ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  message,
                  style: const TextStyle(fontSize: 11.5, color: kBody),
                ),
              ),
              if (app.sessionError != null)
                TextButton(
                  onPressed: () => app.refresh(),
                  child: Text(tr("Retry"), style: TextStyle(fontSize: 11)),
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ShellTab {
  const _ShellTab(this.key, this.page, this.destination);

  final String key;
  final Widget page;
  final NavigationDestination destination;
}
