import 'package:material_ui/material_ui.dart';

import 'core/app_state.dart';
import 'core/theme.dart';
import 'screens/login_screen.dart';
import 'screens/shell.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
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
  late ThemeData _theme;
  late String _themeKey;
  late String _authKey;

  @override
  void initState() {
    super.initState();
    _theme = _buildTheme();
    _themeKey = _currentThemeKey;
    _authKey = _currentAuthKey;
    widget.state.addListener(_onStateChanged);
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
    setState(() {
      if (themeKey != _themeKey) {
        _themeKey = themeKey;
        _theme = _buildTheme();
      }
      _authKey = authKey;
    });
  }

  @override
  Widget build(BuildContext context) {
    return ScrobScope(
      notifier: widget.state,
      child: MaterialApp(
        title: 'Scrobr',
        debugShowCheckedModeBanner: false,
        theme: _theme,
        home: widget.state.isLoggedIn && widget.state.hasServer
            ? const AppShell()
            : const LoginScreen(),
      ),
    );
  }
}
