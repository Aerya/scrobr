import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/calendar_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  testWidgets('calendar starts on today and keeps past days accessible', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final state = _CalendarState();
    await tester.pumpWidget(
      ScrobScope(
        notifier: state,
        child: const MaterialApp(home: CalendarScreen()),
      ),
    );
    await tester.pumpAndSettle();

    final scroll = tester.state<ScrollableState>(
      find.descendant(
        of: find.byType(CustomScrollView),
        matching: find.byType(Scrollable),
      ),
    );
    expect(scroll.position.pixels, 0);
    expect(find.text('Next 21 days · 1 items'), findsOneWidget);
    expect(find.text('Today'), findsOneWidget);
    expect(find.text('Nothing airing'), findsOneWidget);

    await tester.drag(find.byType(CustomScrollView), const Offset(0, 250));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, lessThan(0));
    expect(find.text('Past episode').hitTestable(), findsOneWidget);

    await tester.tap(find.text('14d'));
    await tester.pumpAndSettle();
    expect(scroll.position.pixels, 0);
    expect(find.text('Next 14 days · 1 items'), findsOneWidget);
    expect(state.requestedDays, [21, 14]);
    await tester.pumpWidget(const SizedBox());
    state.dispose();
  });
}

class _CalendarState extends AppState {
  final requestedDays = <int>[];

  @override
  Future<void> setCalendarDays(int value) async {
    calendarDays = value;
  }

  @override
  Future<List<Map<String, dynamic>>> followingItems({
    bool refresh = false,
  }) async => [];

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    requestedDays.add(query!['days'] as int);
    return <String, dynamic>{
      'calendar': {
        'today': '2026-12-10',
        'entries': [
          for (final (date, title, episode) in [
            ('2026-12-09', 'Past episode', 1),
            ('2026-12-11', 'Future episode', 2),
          ])
            {
              'media_type': 'episode',
              'air_date': date,
              'show_tmdb_id': 123,
              'show_title': title,
              'season_number': 1,
              'episode_number': episode,
              'episode_name': title,
            },
        ],
      },
    };
  }

  @override
  String? imageUrl(String? path, {String size = 'w500'}) => null;
}
