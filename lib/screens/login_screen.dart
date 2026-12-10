import 'package:flutter/services.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/api.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/server_security.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import 'qr_scan_screen.dart';

class LoginScreen extends StatefulWidget {
  const LoginScreen({super.key});

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _apiKey = TextEditingController();
  final _serverUrl = TextEditingController();
  bool _remember = true;
  bool _obscure = true;
  bool _busy = false;
  bool _apiKeyMode = false;
  String? _error;
  bool _registrationEnabled = false;

  bool _registrationChecked = false;

  @override
  void initState() {
    super.initState();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final app = ScrobScope.of(context);
    if (app.hasServer && !_registrationChecked) {
      _registrationChecked = true;
      _checkRegistration();
    }
  }

  Future<void> _checkRegistration() async {
    final app = ScrobScope.of(context);
    if (!app.hasServer) return;
    final result = await app.tryGet('/auth/registration-status');
    if (!mounted) return;
    setState(() => _registrationEnabled = asMap(result).b('enabled'));
  }

  @override
  void dispose() {
    _username.dispose();
    _password.dispose();
    _apiKey.dispose();
    _serverUrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final app = ScrobScope.of(context);
    if (!app.hasServer) {
      setState(() => _error = tr("Connect to your server first"));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_apiKeyMode) {
        await app.loginWithApiKey(_apiKey.text);
      } else {
        final result = await app.login(
          _username.text,
          _password.text,
          remember: _remember,
        );
        TextInput.finishAutofillContext();
        if (result['requires_2fa'] == true) {
          final temp = result.s('temp_token');
          if (temp == null || temp.isEmpty) {
            throw ApiException(
              0,
              tr("Server did not return a 2FA challenge token"),
            );
          }
          final ok = await _promptTwoFactor(temp);
          if (!ok) return;
        }
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<bool> _promptTwoFactor(String tempToken) async {
    if (!mounted) return false;
    final app = ScrobScope.of(context);
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _TwoFactorDialog(app: app, tempToken: tempToken),
    );
    return result == true;
  }

  Future<void> _scanServerQr() async {
    final raw = await Navigator.push<String>(
      context,
      MaterialPageRoute(builder: (_) => const QrScanScreen()),
    );
    if (raw == null || !mounted) return;
    final parsed = parseQrPayload(raw);
    setState(() {
      if (parsed.server != null) _serverUrl.text = parsed.server!;
      if (parsed.apiKey != null) {
        _apiKey.text = parsed.apiKey!;
        _apiKeyMode = true;
      }
    });
  }

  Future<void> _pasteServer() async {
    final data = await Clipboard.getData('text/plain');
    final text = data?.text?.trim();
    if (text == null || text.isEmpty) return;
    _serverUrl.text = text;
    setState(() {});
  }

  Future<void> _connectServer() async {
    final app = ScrobScope.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final origin = await AppState.verifyServer(_serverUrl.text);
      await app.setServer(origin);
      _registrationChecked = false;
      await _checkRegistration();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _changeServer() async {
    final app = ScrobScope.of(context);
    final controller = TextEditingController(text: app.server);
    final value = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Scrob server")),
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(
            labelText: tr("Server URL"),
            hintText: 'https://your-server.example',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, controller.text),
            child: Text(tr("Save")),
          ),
        ],
      ),
    );
    controller.dispose();
    if (value == null || value.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final origin = await AppState.verifyServer(value);
      await app.setServer(origin);
      _registrationChecked = false;
      await _checkRegistration();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr("Server set to {0}", [app.server]))),
        );
      }
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _forgotPassword() async {
    final app = ScrobScope.of(context);
    final email = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Reset password")),
        content: TextField(
          controller: email,
          keyboardType: TextInputType.emailAddress,
          autofocus: true,
          decoration: InputDecoration(labelText: tr("Account email")),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Send")),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        final result = asMap(
          await ApiClient(baseUrl: app.proxyUrl)
              .post('/auth/forgot-password', {'email': email.text.trim()}),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(result.s('message') ?? tr("Check your email")),
            ),
          );
        }
      } on ApiException catch (e) {
        if (mounted) setState(() => _error = e.message);
      }
    }
    email.dispose();
  }

  Future<void> _register() async {
    final app = ScrobScope.of(context);
    final email = TextEditingController();
    final username = TextEditingController();
    final password = TextEditingController();
    final created = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Create account")),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: email,
                keyboardType: TextInputType.emailAddress,
                decoration: InputDecoration(labelText: tr("Email")),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: username,
                decoration: InputDecoration(labelText: tr("Username")),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: password,
                obscureText: true,
                decoration: InputDecoration(labelText: tr("Password")),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Create")),
          ),
        ],
      ),
    );
    if (created != true) {
      email.dispose();
      username.dispose();
      password.dispose();
      return;
    }
    try {
      await ApiClient(baseUrl: app.proxyUrl).post('/auth/register', {
        'email': email.text.trim(),
        'username': username.text.trim(),
        'password': password.text,
      });
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr("Account created. Check your email if validation is on."),
          ),
        ),
      );
      _username.text = username.text.trim();
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
      }
    } finally {
      email.dispose();
      username.dispose();
      password.dispose();
    }
  }

  Widget _serverSetup() {
    final httpHint = insecureServerHint(_serverUrl.text);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _BrandHeader(
                    subtitle: tr(
                      "Connect to your own Scrob server to get started.",
                    ),
                  ),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: kBorder),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.4),
                          blurRadius: 30,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          tr("Server URL"),
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          tr(
                            "The app verifies the server before saving it. Use the address of your self-hosted Scrob instance.",
                          ),
                          style: TextStyle(
                            fontSize: 11,
                            color: kMuted,
                            height: 1.4,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextField(
                          controller: _serverUrl,
                          autofocus: true,
                          keyboardType: TextInputType.url,
                          textInputAction: TextInputAction.done,
                          autocorrect: false,
                          onChanged: (_) => setState(() {}),
                          onSubmitted: (_) {
                            if (!_busy) _connectServer();
                          },
                          decoration: InputDecoration(
                            labelText: tr("Server URL"),
                            hintText: 'https://your-server.example',
                            prefixIcon: const Icon(Icons.dns_outlined),
                            suffixIcon: IconButton(
                              tooltip: tr("Paste server URL"),
                              onPressed: _pasteServer,
                              icon: const Icon(Icons.content_paste_rounded),
                            ),
                          ),
                        ),
                        const SizedBox(height: 8),
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(
                            onPressed: _scanServerQr,
                            icon: const Icon(Icons.qr_code_scanner_rounded),
                            label: Text(tr("Scan server QR")),
                          ),
                        ),
                        if (httpHint != null) ...[
                          const SizedBox(height: 8),
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const Icon(
                                Icons.warning_amber_rounded,
                                size: 16,
                                color: kAmber,
                              ),
                              const SizedBox(width: 6),
                              Expanded(
                                child: Text(
                                  httpHint,
                                  style: const TextStyle(
                                    fontSize: 11,
                                    height: 1.4,
                                    color: kAmber,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                        if (_error != null) ...[
                          const SizedBox(height: 10),
                          _ErrorBanner(_error!),
                        ],
                        const SizedBox(height: 14),
                        FilledButton(
                          onPressed: _busy ? null : _connectServer,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size.fromHeight(52),
                          ),
                          child: _busy
                              ? const SizedBox(
                                  width: 18,
                                  height: 18,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(tr("Connect")),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    if (!app.hasServer) return _serverSetup();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  _BrandHeader(
                    subtitle: tr("Your library, watch history and lists."),
                  ),
                  Container(
                    padding: const EdgeInsets.all(20),
                    decoration: BoxDecoration(
                      color: kSurface,
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(color: kBorder),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.4),
                          blurRadius: 30,
                          offset: const Offset(0, 12),
                        ),
                      ],
                    ),
                    child: AutofillGroup(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          SegmentedTabs<bool>(
                            segments: [
                              ButtonSegment(
                                value: false,
                                label: Text(tr("Password")),
                              ),
                              ButtonSegment(
                                value: true,
                                label: Text(tr("API key")),
                              ),
                            ],
                            selected: {_apiKeyMode},
                            onSelectionChanged: (value) => setState(() {
                              _apiKeyMode = value.first;
                              _error = null;
                            }),
                          ),
                          const SizedBox(height: 18),
                          if (_apiKeyMode) ...[
                            TextField(
                              controller: _apiKey,
                              obscureText: true,
                              decoration: InputDecoration(
                                labelText: tr("Scrob API key"),
                                hintText: tr("Paste your API key"),
                                prefixIcon: Icon(Icons.key_rounded),
                              ),
                              onSubmitted: (_) => _submit(),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              tr(
                                "API-key sessions can browse, track and sync data. Account, comments and admin settings need a password login.",
                              ),
                              style: TextStyle(color: kMuted, fontSize: 11),
                            ),
                          ] else ...[
                            TextField(
                              controller: _username,
                              textInputAction: TextInputAction.next,
                              autofillHints: const [AutofillHints.username],
                              decoration: InputDecoration(
                                labelText: tr("Username"),
                                prefixIcon: Icon(Icons.person_outline_rounded),
                              ),
                            ),
                            const SizedBox(height: 10),
                            TextField(
                              controller: _password,
                              obscureText: _obscure,
                              textInputAction: TextInputAction.done,
                              autofillHints: const [AutofillHints.password],
                              onSubmitted: (_) => _submit(),
                              decoration: InputDecoration(
                                labelText: tr("Password"),
                                prefixIcon: const Icon(
                                  Icons.lock_outline_rounded,
                                ),
                                suffixIcon: IconButton(
                                  onPressed: () =>
                                      setState(() => _obscure = !_obscure),
                                  icon: Icon(
                                    _obscure
                                        ? Icons.visibility_outlined
                                        : Icons.visibility_off_outlined,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(height: 4),
                            CheckboxListTile(
                              contentPadding: EdgeInsets.zero,
                              dense: true,
                              value: _remember,
                              onChanged: (v) =>
                                  setState(() => _remember = v ?? true),
                              title: Text(
                                tr("Stay logged in"),
                                style: TextStyle(fontSize: 12),
                              ),
                              controlAffinity: ListTileControlAffinity.leading,
                            ),
                          ],
                          if (_error != null) ...[
                            const SizedBox(height: 10),
                            _ErrorBanner(_error!),
                          ],
                          const SizedBox(height: 14),
                          FilledButton(
                            onPressed: _busy ? null : _submit,
                            style: FilledButton.styleFrom(
                              minimumSize: const Size.fromHeight(52),
                            ),
                            child: _busy
                                ? const SizedBox(
                                    width: 18,
                                    height: 18,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                      color: Colors.white,
                                    ),
                                  )
                                : Text(
                                    _apiKeyMode ? tr("Connect") : tr("Sign in"),
                                  ),
                          ),
                          if (_registrationEnabled && !_apiKeyMode) ...[
                            const SizedBox(height: 8),
                            TextButton(
                              onPressed: _busy ? null : _register,
                              child: Text(tr("Create an account")),
                            ),
                          ],
                          if (!_apiKeyMode)
                            TextButton(
                              onPressed: _busy ? null : _forgotPassword,
                              child: Text(
                                tr("Forgot password?"),
                                style: TextStyle(fontSize: 11),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 18),
                  TextButton.icon(
                    onPressed: _changeServer,
                    icon: const Icon(Icons.dns_outlined, size: 16),
                    label: Text(
                      app.server.replaceFirst(RegExp(r'^https?://'), ''),
                      style: const TextStyle(fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _TwoFactorDialog extends StatefulWidget {
  const _TwoFactorDialog({required this.app, required this.tempToken});

  final AppState app;
  final String tempToken;

  @override
  State<_TwoFactorDialog> createState() => _TwoFactorDialogState();
}

class _TwoFactorDialogState extends State<_TwoFactorDialog> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.isEmpty) {
      setState(() => _error = tr("Enter your authenticator code"));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await widget.app.completeTwoFactor(widget.tempToken, code);
      if (mounted) Navigator.pop(context, true);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() => _error = e.message);
        _code.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _code.text.length,
        );
      }
    } catch (e) {
      if (mounted) setState(() => _error = friendlyError(e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return AlertDialog(
      title: Text(tr("Two-factor authentication")),
      content: AutofillGroup(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              tr(
                "Enter the 6-digit code from your authenticator app. A backup code also works.",
              ),
              style: TextStyle(fontSize: 12, color: kMuted, height: 1.4),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _code,
              autofocus: true,
              keyboardType: TextInputType.number,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.oneTimeCode],
              onSubmitted: (_) => _verify(),
              decoration: InputDecoration(
                labelText: tr("Authenticator code"),
                hintText: '123456',
              ),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(
                _error!,
                style: const TextStyle(color: kDanger, fontSize: 11),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.pop(context, false),
          child: Text(tr("Cancel")),
        ),
        FilledButton(
          onPressed: _busy ? null : _verify,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(tr("Verify")),
        ),
      ],
    );
  }
}

/// Logo with a soft accent glow, app name and a one-line subtitle.
class _BrandHeader extends StatelessWidget {
  const _BrandHeader({required this.subtitle});

  final String subtitle;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Column(
      children: [
        Stack(
          alignment: Alignment.center,
          children: [
            Container(
              width: 150,
              height: 150,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                gradient: RadialGradient(
                  colors: [
                    kAccent.withValues(alpha: 0.28),
                    kAccent.withValues(alpha: 0),
                  ],
                ),
              ),
            ),
            SvgPicture.asset(
              'assets/scrobr.svg',
              width: 84,
              height: 84,
              placeholderBuilder: (_) =>
                  Icon(Icons.movie_filter_rounded, size: 76, color: kAccent),
            ),
          ],
        ),
        const SizedBox(height: 6),
        const Text(
          'Scrobr',
          textAlign: TextAlign.center,
          style: TextStyle(
            fontSize: 34,
            fontWeight: FontWeight.w900,
            letterSpacing: -1.2,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          subtitle,
          textAlign: TextAlign.center,
          style: const TextStyle(color: kMuted, fontSize: 13.5),
        ),
        const SizedBox(height: 28),
      ],
    );
  }
}

class _ErrorBanner extends StatelessWidget {
  const _ErrorBanner(this.message);

  final String message;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: kDanger.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: kDanger.withValues(alpha: 0.35)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Icon(Icons.error_outline_rounded, size: 16, color: kDanger),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(color: Color(0xFFFCA5A5), fontSize: 12.5),
            ),
          ),
        ],
      ),
    );
  }
}
