import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:scrobr/core/app_state.dart';
import 'package:scrobr/core/home_sort.dart';
import 'package:scrobr/l10n/fr.dart';
import 'package:scrobr/l10n/strings.dart';
import 'package:scrobr/main.dart';
import 'package:scrobr/screens/discover_screen.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  tearDown(() => AppStrings.languageCode = 'en');

  test('system language resolves French and falls back to English', () {
    expect(AppStrings.resolve('system', 'fr'), 'fr');
    expect(AppStrings.resolve('system', 'de'), 'en');
    expect(AppStrings.resolve('en', 'fr'), 'en');
    expect(AppStrings.resolve('fr', 'en'), 'fr');
  });

  test('catalog preserves every interpolation argument', () {
    Set<String> slots(String text) =>
        RegExp(r'\{\d+\}').allMatches(text).map((m) => m.group(0)!).toSet();
    for (final entry in frenchMessages.entries) {
      expect(slots(entry.value), slots(entry.key), reason: entry.key);
    }
  });

  test('French labels keep protocol IDs and user arguments intact', () {
    AppStrings.languageCode = 'fr';
    expect(tr('Settings'), 'Paramètres');
    expect(HomeSort.title.id, 'title');
    expect(HomeSort.title.label, 'Titre');
    expect(
      tr('No Scrob server found at {0}', ['https://example/{0}']),
      contains('https://example/{0}'),
    );
    expect(
      tr('A title supplied by the server'),
      'A title supplied by the server',
    );
    AppStrings.languageCode = 'en';
    expect(tr('Settings'), 'Settings');
  });

  for (final language in ['en', 'fr']) {
    testWidgets('discovery sends stable server filters in $language', (
      tester,
    ) async {
      AppStrings.languageCode = language;
      final state = _DiscoveryState();
      await tester.pumpWidget(
        MaterialApp(
          locale: Locale(language),
          supportedLocales: const [Locale('en'), Locale('fr')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: ScrobScope(notifier: state, child: const DiscoverScreen()),
        ),
      );
      await tester.pumpAndSettle();
      expect(state.query?['genre'], ['Drama']);
      expect(state.query?['status'], 'Returning Series');
      expect(state.query?['original_language'], 'ko');
      await tester.pumpWidget(const SizedBox());
      state.dispose();
    }, timeout: const Timeout(Duration(seconds: 45)));
  }

  testWidgets('language changes on the current route and survives restart', (
    tester,
  ) async {
    SharedPreferences.setMockInitialValues({});
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    for (final name in ['secure', 'notifications', 'deeplinks']) {
      messenger.setMockMethodCallHandler(
        MethodChannel('com.dw.scrobr/$name'),
        (call) async => null,
      );
      addTearDown(
        () => messenger.setMockMethodCallHandler(
          MethodChannel('com.dw.scrobr/$name'),
          null,
        ),
      );
    }
    debugPrint('Language test: initialize');
    final state = AppState();
    await tester.runAsync(state.init);
    debugPrint('Language test: mount');
    await tester.pumpWidget(ScrobApp(state: state));
    await tester.pumpAndSettle();
    final navigator = tester.state<NavigatorState>(find.byType(Navigator));
    navigator.push(
      MaterialPageRoute<void>(builder: (_) => const _LanguageProbe()),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Keep my draft');
    debugPrint('Language test: French');
    await tester.runAsync(() => state.setLanguage('fr'));
    await tester.pumpAndSettle();
    expect(find.text('Paramètres'), findsOneWidget);
    expect(find.text('Keep my draft'), findsOneWidget);
    expect(navigator.canPop(), isTrue);
    debugPrint('Language test: restore');
    final restored = AppState();
    await tester.runAsync(restored.init);
    expect(restored.languageCode, 'fr');
    debugPrint('Language test: English');
    await tester.runAsync(() => state.setLanguage('en'));
    await tester.pumpAndSettle();
    expect(find.text('Settings'), findsOneWidget);
    expect(find.text('Keep my draft'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
    restored.dispose();
    state.dispose();
  }, timeout: const Timeout(Duration(seconds: 45)));
}

class _LanguageProbe extends StatelessWidget {
  const _LanguageProbe();
  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Scaffold(
      body: Column(children: [Text(tr('Settings')), const TextField()]),
    );
  }
}

class _DiscoveryState extends AppState {
  Map<String, dynamic>? query;
  @override
  Future<dynamic> tryGet(
    String path, [
    Map<String, dynamic>? parameters,
    Duration? cacheTtl,
  ]) async {
    if (path == '/media/tmdb/list') query = parameters;
    return <String, dynamic>{'results': <dynamic>[]};
  }
}
