import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/screens/show_screen.dart';

void main() {
  testWidgets('show details request action posts a series request', (
    tester,
  ) async {
    final state = _FakeState();
    await tester.pumpWidget(
      ScrobScope(
        notifier: state,
        child: MaterialApp(home: const ShowScreen(tmdbId: 123)),
      ),
    );
    await tester.pumpAndSettle();

    final request = find.text('Request');
    expect(request, findsOneWidget);
    await tester.ensureVisible(request);
    await tester.pumpAndSettle();
    await tester.tap(request);
    await tester.pumpAndSettle();
    expect(state.posts, ['/media/series/123/request']);
  });

  testWidgets('show details hide request action unless enabled', (
    tester,
  ) async {
    final state = _FakeState(requestEnabled: false);
    await tester.pumpWidget(
      ScrobScope(
        notifier: state,
        child: MaterialApp(home: const ShowScreen(tmdbId: 123)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Request'), findsNothing);
  });
}

class _FakeState extends AppState {
  _FakeState({this.requestEnabled = true});

  final bool requestEnabled;
  final List<String> posts = [];

  Map<String, dynamic> get _detail => {
    'tmdb_id': 123,
    'title': 'Test Show',
    'request_enabled': requestEnabled,
    'request_status': null,
    'in_library': false,
    'user_rating': 0,
    'watch_pct': 0,
    'seasons_meta': <dynamic>[],
    'season_states': <String, dynamic>{},
    'rewatch': <String, dynamic>{},
    'genres': <dynamic>[],
    'networks': <dynamic>[],
    'cast': <dynamic>[],
  };

  @override
  Future<dynamic> get(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path == '/shows/123') return _detail;
    return <String, dynamic>{};
  }

  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? query,
    Duration? cacheTtl,
  ]) async {
    if (path.endsWith('/episode-orders')) {
      return <String, dynamic>{'orders': <dynamic>[]};
    }
    return <String, dynamic>{'results': <dynamic>[]};
  }

  @override
  Future<dynamic> post(
    String path, [
    Object? body,
    Map<String, dynamic>? query,
  ]) async {
    posts.add(path);
    return <String, dynamic>{'message': 'Request sent'};
  }

  @override
  String? imageUrl(String? path, {String size = 'w500'}) => null;

  @override
  String? directImageUrl(String? url) => null;

  @override
  Map<String, String>? imageHeaders(String? url) => null;
}
