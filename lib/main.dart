import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/deep_links.dart';
import 'core/theme.dart';
import 'screens/login_screen.dart';
import 'screens/movie_screen.dart';
import 'screens/shell.dart';
import 'screens/show_screen.dart';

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
  runApp(ScrobApp(state: state));
}

class ScrobApp extends StatefulWidget {
  const ScrobApp({super.key, required this.state});

  final AppState state;

  @override
  State<ScrobApp> createState() => _ScrobAppState();
}

class _ScrobAppState extends State<ScrobApp> {
  final _navigatorKey = GlobalKey<NavigatorState>();
  late ThemeData _theme;
  late String _themeKey;
  late String _authKey;
  DeepLinkTarget? _pendingLink;

  @override
  void initState() {
    super.initState();
    _theme = _buildTheme();
    _themeKey = _currentThemeKey;
    _authKey = _currentAuthKey;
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
      MaterialPageRoute<void>(
        builder: (_) => target.isShow
            ? ShowScreen(tmdbId: target.tmdbId)
            : MovieScreen(tmdbId: target.tmdbId),
      ),
    );
  }

  @override
  void dispose() {
    widget.state.removeListener(_onStateChanged);
    super.dispose();
  }

  ThemeData _buildTheme() =>
      buildTheme(fontFamily: widget.state.fontFamily);

  String get _currentThemeKey => [
        widget.state.fontId,
        widget.state.accentId,
        widget.state.accentSolidId ?? '',
      ].join('|');

  String get _currentAuthKey =>
      '${widget.state.isLoggedIn}|${widget.state.hasServer}';

  void _onStateChanged() {
    final themeKey = _currentThemeKey;
    final authKey = _currentAuthKey;
    if (themeKey == _themeKey && authKey == _authKey) return;
    final becameLoggedIn = _authKey != authKey && widget.state.isLoggedIn;
    setState(() {
      if (themeKey != _themeKey) {
        _themeKey = themeKey;
        _theme = _buildTheme();
      }
      _authKey = authKey;
    });
    if (becameLoggedIn && _pendingLink != null) {
      final pending = _pendingLink!;
      _pendingLink = null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        final navigator = _navigatorKey.currentState;
        navigator?.push(
          MaterialPageRoute<void>(
            builder: (_) => pending.isShow
                ? ShowScreen(tmdbId: pending.tmdbId)
                : MovieScreen(tmdbId: pending.tmdbId),
          ),
        );
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return ScrobScope(
      notifier: widget.state,
      child: MaterialApp(
        title: 'Scrobr',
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
