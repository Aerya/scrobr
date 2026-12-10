import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/deep_links.dart';
import 'core/routes.dart';
import 'core/theme.dart';
import 'l10n/strings.dart';
import 'screens/login_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
  SystemChrome.setSystemUIOverlayStyle(
    const SystemUiOverlayStyle(
      statusBarColor: Colors.transparent,
      systemNavigationBarColor: Colors.transparent,
    ),
  );
  final state = AppState();
  await state.init();
  await initializeDateFormatting();
  runApp(ScrobApp(state: state));
}

class ScrobApp extends StatefulWidget {
  const ScrobApp({super.key, required this.state});

  final AppState state;

  @override
  State<ScrobApp> createState() => _ScrobAppState();
}

class _ScrobAppState extends State<ScrobApp> with WidgetsBindingObserver {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late ThemeData _theme;
  late String _themeKey;
  late String _authKey;
  late String _languageKey;
  DeepLinkTarget? _pendingLink;

  @override
  void initState() {
    super.initState();
    _theme = _buildTheme();
    _themeKey = _currentThemeKey;
    _authKey = _currentAuthKey;
    _languageKey = widget.state.languageCode;
    WidgetsBinding.instance.addObserver(this);
    widget.state.addListener(_onStateChanged);
    DeepLinks.listen(_handleLink);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final initial = await DeepLinks.initial();
      if (initial != null) _handleLink(initial);
    });
  }

  void _handleLink(String url) {
    if (!mounted) return;
    final target = parseDeepLink(url);
    if (target == null) return;
    if (!widget.state.isLoggedIn) {
      _pendingLink = target;
      return;
    }
    _pendingLink = null;
    final navigator = _navigatorKey.currentState;
    if (navigator == null) return;
    navigator.push(
      target.isShow ? showRoute(target.tmdbId) : movieRoute(target.tmdbId),
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.state.removeListener(_onStateChanged);
    super.dispose();
  }

  ThemeData _buildTheme() => buildTheme(fontFamily: widget.state.fontFamily);

  String get _currentThemeKey => [
    widget.state.fontId,
    widget.state.accentId,
    widget.state.accentSolidId ?? '',
    // The Allo sliders rebuild the theme, so their values are part of the key.
    widget.state.alloFont.signature,
  ].join('|');

  String get _currentAuthKey =>
      '${widget.state.isLoggedIn}|${widget.state.hasServer}';

  void _onStateChanged() {
    final themeKey = _currentThemeKey;
    final authKey = _currentAuthKey;
    final languageKey = widget.state.languageCode;
    if (themeKey == _themeKey &&
        authKey == _authKey &&
        languageKey == _languageKey)
      return;
    final becameLoggedIn = _authKey != authKey && widget.state.isLoggedIn;
    setState(() {
      if (themeKey != _themeKey) {
        _themeKey = themeKey;
        _theme = _buildTheme();
      }
      _authKey = authKey;
      _languageKey = languageKey;
    });
    if (becameLoggedIn && _pendingLink != null) {
      final pending = _pendingLink!;
      _pendingLink = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = _navigatorKey.currentState;
        navigator?.push(
          pending.isShow
              ? showRoute(pending.tmdbId)
              : movieRoute(pending.tmdbId),
        );
      });
    }
  }

  @override
  void didChangeLocales(List<Locale>? locales) {
    if (widget.state.languageCode == 'system') setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final language = AppStrings.resolve(
      widget.state.languageCode,
      WidgetsBinding.instance.platformDispatcher.locale.languageCode,
    );
    AppStrings.languageCode = language;
    Intl.defaultLocale = language;
    return ScrobScope(
      notifier: widget.state,
      child: MaterialApp(
        title: 'Scrobr',
        locale: Locale(language),
        supportedLocales: const [Locale('en'), Locale('fr')],
        localizationsDelegates: GlobalMaterialLocalizations.delegates,
        debugShowCheckedModeBanner: false,
        navigatorKey: _navigatorKey,
        theme: _theme,
        home: widget.state.isLoggedIn && widget.state.hasServer
            ? const AppShell()
            : const LoginScreen(),
      ),
    );
  }
}
