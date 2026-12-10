import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:material_ui/material_ui.dart' hide Text;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/admin_tools.dart';
import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/format.dart';
import '../core/friendly_error.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import 'requests_screen.dart';

class AdminScreen extends StatefulWidget {
  const AdminScreen({super.key});

  @override
  State<AdminScreen> createState() => _AdminScreenState();
}

class _AdminScreenState extends State<AdminScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  Future<Map<String, dynamic>>? _settings;
  Future<List<Map<String, dynamic>>>? _users;
  Future<Map<String, dynamic>>? _cache;
  bool _backingUp = false;
  bool _restoring = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _settings ??= _loadSettings();
    _users ??= _loadUsers();
    _cache ??= _loadCache();
  }

  Future<Map<String, dynamic>> _loadSettings() async =>
      asMap(await ScrobScope.of(context).get('/admin/settings'));

  Future<List<Map<String, dynamic>>> _loadUsers() async {
    final data = await ScrobScope.of(context).get('/admin/users');
    return asMaps(data);
  }

  Future<Map<String, dynamic>> _loadCache() async =>
      asMap(await ScrobScope.of(context).get('/admin/maintenance/cache-stats'));

  void _reload() {
    setState(() {
      _settings = _loadSettings();
      _users = _loadUsers();
      _cache = _loadCache();
    });
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    if (!app.isAdmin) {
      return Scaffold(
        appBar: AppBar(title: Text(tr("Admin"))),
        body: EmptyState(
          title: tr("Admin access required"),
          body: tr("Sign in with an admin account to use these tools."),
          icon: Icons.lock_outline_rounded,
        ),
      );
    }
    return Scaffold(
      appBar: AppBar(
        title: Text(tr("Admin")),
        actions: [
          IconButton(
            tooltip: tr("Create user"),
            onPressed: _createUser,
            icon: const Icon(Icons.person_add_alt_1_rounded),
          ),
          IconButton(
            tooltip: tr("Open web admin"),
            onPressed: () async {
              final app = ScrobScope.of(context);
              await launchUrl(
                Uri.parse('${app.server}/admin'),
                mode: LaunchMode.externalApplication,
              );
            },
            icon: const Icon(Icons.public_rounded),
          ),
          IconButton(
            tooltip: tr("Requests"),
            onPressed: () => Navigator.of(
              context,
            ).push(MaterialPageRoute(builder: (_) => const RequestsScreen())),
            icon: const Icon(Icons.inbox_outlined),
          ),
          IconButton(
            onPressed: _reload,
            icon: const Icon(Icons.refresh_rounded),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: tr("Settings")),
            Tab(text: tr("Users")),
            Tab(text: tr("Maintenance")),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabs,
        children: [_settingsTab(), _usersTab(), _maintenanceTab()],
      ),
    );
  }

  Widget _settingsTab() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _settings,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView();
        }
        if (snapshot.hasError) {
          return ErrorView(
            message: friendlyError(snapshot.error),
            onRetry: _reload,
          );
        }
        return _AdminSettingsForm(
          settings: snapshot.data ?? const {},
          onSaved: _reload,
        );
      },
    );
  }

  Future<void> _backupDatabase() async {
    setState(() => _backingUp = true);
    try {
      final app = ScrobScope.of(context);
      final bytes = await app.getBytes('/admin/backup');
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().toIso8601String().replaceAll(
        RegExp(r'[:.]'),
        '-',
      );
      final file = File('${dir.path}/scrob_backup_$stamp.bak');
      await file.writeAsBytes(bytes, flush: true);
      if (!mounted) return;
      await SharePlus.instance.share(
        ShareParams(
          sharePositionOrigin: Rect.fromLTWH(
            0,
            0,
            MediaQuery.sizeOf(context).width,
            1,
          ),
          files: [XFile(file.path, mimeType: 'application/octet-stream')],
          subject: tr("Scrob database backup"),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not back up database: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _backingUp = false);
    }
  }

  Future<bool> _confirmTyped({
    required String title,
    required String body,
    required String word,
    required String action,
  }) async {
    final input = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(title),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(body),
              const SizedBox(height: 12),
              TextField(
                controller: input,
                autocorrect: false,
                decoration: InputDecoration(
                  labelText: tr("Type {0} to continue", [word]),
                  border: const OutlineInputBorder(),
                ),
                onChanged: (_) => setDialogState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext, false),
              child: Text(tr("Cancel")),
            ),
            FilledButton(
              onPressed: input.text.trim() == word
                  ? () => Navigator.pop(dialogContext, true)
                  : null,
              child: Text(action),
            ),
          ],
        ),
      ),
    );
    input.dispose();
    return ok == true;
  }

  Future<void> _restoreDatabase() async {
    final ok = await _confirmTyped(
      title: tr("Restore database?"),
      body: tr(
        "This replaces all server data with the selected .bak backup. This cannot be undone.",
      ),
      word: 'RESTORE',
      action: tr("Choose file"),
    );
    if (!ok) return;
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['bak'],
    );
    if (picked == null) return;
    setState(() => _restoring = true);
    try {
      final bytes = await picked.readAsBytes();
      final response = asMap(
        await ScrobScope.of(context).postMultipart(
          '/admin/restore',
          field: 'file',
          bytes: bytes,
          filename: picked.name.isEmpty ? 'scrob-backup.bak' : picked.name,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              response.s('status') == 'restored'
                  ? tr("Database restored")
                  : (response.s('message') ?? tr("Restore finished")),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not restore database: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _restoring = false);
    }
  }

  Future<void> _createUser() async {
    final username = TextEditingController();
    final email = TextEditingController();
    final password = TextEditingController();
    var isAdmin = false;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setState) => AlertDialog(
          title: Text(tr("Create user")),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: username,
                  decoration: InputDecoration(labelText: tr("Username")),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: email,
                  keyboardType: TextInputType.emailAddress,
                  decoration: InputDecoration(labelText: tr("Email")),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: password,
                  obscureText: true,
                  decoration: InputDecoration(labelText: tr("Password")),
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr("Administrator")),
                  value: isAdmin,
                  onChanged: (v) => setState(() => isAdmin = v),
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
      ),
    );
    if (ok == true) {
      try {
        await ScrobScope.of(context).post('/admin/users', {
          'username': username.text.trim(),
          'email': email.text.trim(),
          'password': password.text,
          'is_admin': isAdmin,
        });
        _reload();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr("Could not create user: {0}", [friendlyError(e)]),
              ),
            ),
          );
        }
      }
    }
    username.dispose();
    email.dispose();
    password.dispose();
  }

  Future<void> _resetPassword(Map<String, dynamic> user) async {
    final id = user.i('id');
    if (id == null) return;
    final password = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Reset password for {0}", [user.s('username') ?? ''])),
        content: TextField(
          controller: password,
          obscureText: true,
          autofocus: true,
          decoration: InputDecoration(labelText: tr("New password")),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Reset")),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await ScrobScope.of(
          context,
        ).post('/admin/users/$id/reset-password', {'password': password.text});
        _reload();
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr("Could not reset password: {0}", [friendlyError(e)]),
              ),
            ),
          );
        }
      }
    }
    password.dispose();
  }

  Future<void> _disable2fa(Map<String, dynamic> user) async {
    final id = user.i('id');
    if (id == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Disable 2FA?")),
        content: Text(user.s('username') ?? ''),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Disable")),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await ScrobScope.of(context).post('/admin/users/$id/disable-2fa');
      _reload();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not disable 2FA: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Widget _usersTab() {
    return FutureBuilder<List<Map<String, dynamic>>>(
      future: _users,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView();
        }
        if (snapshot.hasError) {
          return ErrorView(
            message: friendlyError(snapshot.error),
            onRetry: _reload,
          );
        }
        final users = snapshot.data ?? const [];
        return ListView.separated(
          padding: const EdgeInsets.fromLTRB(12, 8, 12, 24),
          itemCount: users.length,
          separatorBuilder: (_, __) => const SizedBox(height: 8),
          itemBuilder: (context, index) {
            final user = users[index];
            final id = user.i('id');
            return ListTile(
              tileColor: kSurface,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(kRadius),
                side: const BorderSide(color: kBorder),
              ),
              leading: UserAvatar(
                url: ScrobScope.of(context).imageUrl(user.s('avatar_url')),
                name: user.s('username'),
                size: 38,
              ),
              title: Text(
                user.s('username') ?? '',
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: Text(
                '${user.s('email') ?? ''}${user.b('is_admin') ? tr(" · admin") : ''}',
                style: const TextStyle(fontSize: 10),
              ),
              trailing: PopupMenuButton<String>(
                onSelected: (value) async {
                  if (id == null) return;
                  final app = ScrobScope.of(context);
                  try {
                    if (value == 'admin') {
                      await app.patch('/admin/users/$id/toggle-admin');
                    } else if (value == 'reset') {
                      await _resetPassword(user);
                      return;
                    } else if (value == 'disable2fa') {
                      await _disable2fa(user);
                      return;
                    } else if (value == 'delete') {
                      final username = user.s('username') ?? 'DELETE';
                      final ok = await _confirmTyped(
                        title: tr("Delete user?"),
                        body: tr(
                          "This permanently deletes {0} and their library data.",
                          [username],
                        ),
                        word: username,
                        action: tr("Delete"),
                      );
                      if (!ok) return;
                      await app.delete('/admin/users/$id');
                    }
                    _reload();
                  } catch (e) {
                    if (mounted) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(
                          content: Text(
                            tr("Action failed: {0}", [friendlyError(e)]),
                          ),
                        ),
                      );
                    }
                  }
                },
                itemBuilder: (_) => [
                  PopupMenuItem(
                    value: 'admin',
                    child: Text(
                      user.b('is_admin')
                          ? tr("Remove admin")
                          : tr("Make admin"),
                    ),
                  ),
                  if (user.b('totp_enabled'))
                    PopupMenuItem(
                      value: 'disable2fa',
                      child: Text(tr("Disable 2FA")),
                    ),
                  PopupMenuItem(
                    value: 'reset',
                    child: Text(tr("Reset password")),
                  ),
                  PopupMenuItem(value: 'delete', child: Text(tr("Delete"))),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Widget _maintenanceTab() {
    return FutureBuilder<Map<String, dynamic>>(
      future: _cache,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const LoadingView();
        }
        final cache = snapshot.data ?? const {};
        return ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(14),
              decoration: panelDecoration(),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    tr("Image cache"),
                    style: TextStyle(fontWeight: FontWeight.w800),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    tr("{0} entries · {1}", [
                      cache.i('count') ?? cache.i('entries') ?? 0,
                      cache.d('size_mb') ?? cache.d('size_gb') ?? 0,
                    ]),
                    style: const TextStyle(fontSize: 12, color: kMuted),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            FilledButton.tonal(
              onPressed: () async {
                try {
                  await ScrobScope.of(context)
                      .post('/admin/maintenance/clear-cache');
                  _reload();
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          tr("Could not clear cache: {0}", [friendlyError(e)]),
                        ),
                      ),
                    );
                  }
                }
              },
              child: Text(tr("Clear image cache")),
            ),
            const SizedBox(height: 8),
            FilledButton.tonal(
              onPressed: () async {
                try {
                  final result = asMap(
                    await ScrobScope.of(context)
                        .post('/admin/maintenance/heal'),
                  );
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          result.s('message') ?? tr("Metadata heal started"),
                        ),
                      ),
                    );
                  }
                } catch (e) {
                  if (mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          tr("Could not heal metadata: {0}", [
                            friendlyError(e),
                          ]),
                        ),
                      ),
                    );
                  }
                }
              },
              child: Text(tr("Heal metadata")),
            ),
            const SizedBox(height: 16),
            const Divider(),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _backingUp ? null : _backupDatabase,
              icon: _backingUp
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.download_rounded, size: 18),
              label: Text(tr("Download database backup")),
            ),
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _restoring ? null : _restoreDatabase,
              icon: _restoring
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.upload_file_rounded, size: 18),
              label: Text(tr("Restore database backup")),
            ),
          ],
        );
      },
    );
  }
}

class _AdminSettingsForm extends StatefulWidget {
  const _AdminSettingsForm({required this.settings, required this.onSaved});

  final Map<String, dynamic> settings;
  final VoidCallback onSaved;

  @override
  State<_AdminSettingsForm> createState() => _AdminSettingsFormState();
}

class _AdminSettingsFormState extends State<_AdminSettingsForm> {
  late final _tmdb = TextEditingController(
    text: widget.settings.s('tmdb_api_key'),
  );
  late final _tvdb = TextEditingController(
    text: widget.settings.s('tvdb_api_key'),
  );
  late final _tvdbPin = TextEditingController(
    text: widget.settings.s('tvdb_subscriber_pin'),
  );
  late final _mdblist = TextEditingController(
    text: widget.settings.s('mdblist_api_key'),
  );
  late final _radarrUrl = TextEditingController(
    text: widget.settings.s('radarr_url'),
  );
  late final _radarrToken = TextEditingController(
    text: widget.settings.s('radarr_token'),
  );
  late final _sonarrUrl = TextEditingController(
    text: widget.settings.s('sonarr_url'),
  );
  late final _sonarrToken = TextEditingController(
    text: widget.settings.s('sonarr_token'),
  );
  late final _cacheLimit = TextEditingController(
    text: widget.settings.d('image_cache_limit_gb')?.toString() ?? '',
  );
  late final _defaultOrder = TextEditingController(
    text: widget.settings.s('default_episode_order'),
  );
  late bool _loggedOut = widget.settings.b('enable_logged_out_navigation');
  late bool _disableComments = widget.settings.b('disable_comments');
  late bool _imageCache = widget.settings.b('image_cache_enabled');
  late bool _radarrApproval = widget.settings.b('radarr_require_approval');
  late bool _sonarrApproval = widget.settings.b('sonarr_require_approval');
  bool _saving = false;

  @override
  void dispose() {
    _tmdb.dispose();
    _tvdb.dispose();
    _tvdbPin.dispose();
    _mdblist.dispose();
    _radarrUrl.dispose();
    _radarrToken.dispose();
    _sonarrUrl.dispose();
    _sonarrToken.dispose();
    _cacheLimit.dispose();
    _defaultOrder.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await ScrobScope.of(context).patch('/admin/settings', {
        'tmdb_api_key': _tmdb.text.trim().isEmpty ? null : _tmdb.text.trim(),
        'tvdb_api_key': _tvdb.text.trim().isEmpty ? null : _tvdb.text.trim(),
        'tvdb_subscriber_pin': _tvdbPin.text.trim().isEmpty
            ? null
            : _tvdbPin.text.trim(),
        'mdblist_api_key': _mdblist.text.trim().isEmpty
            ? null
            : _mdblist.text.trim(),
        'radarr_url': _radarrUrl.text.trim().isEmpty
            ? null
            : _radarrUrl.text.trim(),
        'radarr_token': _radarrToken.text.trim().isEmpty
            ? null
            : _radarrToken.text.trim(),
        'sonarr_url': _sonarrUrl.text.trim().isEmpty
            ? null
            : _sonarrUrl.text.trim(),
        'sonarr_token': _sonarrToken.text.trim().isEmpty
            ? null
            : _sonarrToken.text.trim(),
        'radarr_require_approval': _radarrApproval,
        'sonarr_require_approval': _sonarrApproval,
        'image_cache_limit_gb': double.tryParse(_cacheLimit.text.trim()),
        'default_episode_order': _defaultOrder.text.trim().isEmpty
            ? null
            : _defaultOrder.text.trim(),
        'enable_logged_out_navigation': _loggedOut,
        'disable_comments': _disableComments,
        'image_cache_enabled': _imageCache,
      });
      widget.onSaved();
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("Server settings saved"))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not save settings: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _testKey(String path, String key, {String? pin}) async {
    if (key.trim().isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(tr("Enter an API key first"))));
      return;
    }
    try {
      final result = asMap(
        await ScrobScope.of(context).post(path, apiKeyTestBody(key, pin: pin)),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            result.s('message') ??
                result.s('detail') ??
                (result.b('valid')
                    ? tr("Key is valid")
                    : tr("Key test completed")),
          ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Key test failed: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        TextField(
          controller: _tmdb,
          obscureText: true,
          decoration: InputDecoration(labelText: tr("TMDB API key")),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _tvdb,
          obscureText: true,
          decoration: InputDecoration(labelText: tr("TheTVDB API key")),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _tvdbPin,
          obscureText: true,
          decoration: InputDecoration(labelText: tr("TheTVDB subscriber PIN")),
        ),
        const SizedBox(height: 10),
        TextField(
          controller: _mdblist,
          obscureText: true,
          decoration: InputDecoration(labelText: tr("MDBList API key")),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            OutlinedButton(
              onPressed: () =>
                  _testKey('/admin/settings/test-tmdb', _tmdb.text),
              child: Text(tr("Test TMDB")),
            ),
            OutlinedButton(
              onPressed: () => _testKey(
                '/admin/settings/test-tvdb',
                _tvdb.text,
                pin: _tvdbPin.text,
              ),
              child: Text(tr("Test TVDB")),
            ),
            OutlinedButton(
              onPressed: () =>
                  _testKey('/admin/settings/test-mdblist', _mdblist.text),
              child: Text(tr("Test MDBList")),
            ),
          ],
        ),
        const SizedBox(height: 16),
        SectionHeader(title: tr("Radarr / Sonarr requests")),
        const SizedBox(height: 8),
        TextField(
          controller: _radarrUrl,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(labelText: tr("Radarr URL")),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _radarrToken,
          obscureText: true,
          decoration: InputDecoration(labelText: tr("Radarr API key")),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _sonarrUrl,
          keyboardType: TextInputType.url,
          decoration: InputDecoration(labelText: tr("Sonarr URL")),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _sonarrToken,
          obscureText: true,
          decoration: InputDecoration(labelText: tr("Sonarr API key")),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr("Require approval for Radarr requests")),
          value: _radarrApproval,
          onChanged: (v) => setState(() => _radarrApproval = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr("Require approval for Sonarr requests")),
          value: _sonarrApproval,
          onChanged: (v) => setState(() => _sonarrApproval = v),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _defaultOrder,
          decoration: InputDecoration(
            labelText: tr("Default episode order"),
            hintText: tr("e.g. tmdb:aired"),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _cacheLimit,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: tr("Image cache limit (GB)"),
            hintText: tr("empty = unlimited/default"),
          ),
        ),
        const SizedBox(height: 12),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr("Allow browsing without an account")),
          value: _loggedOut,
          onChanged: (v) => setState(() => _loggedOut = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr("Disable comments")),
          value: _disableComments,
          onChanged: (v) => setState(() => _disableComments = v),
        ),
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr("Enable image cache")),
          value: _imageCache,
          onChanged: (v) => setState(() => _imageCache = v),
        ),
        const SizedBox(height: 12),
        FilledButton(
          onPressed: _saving ? null : _save,
          child: Text(_saving ? tr("Saving…") : tr("Save server settings")),
        ),
      ],
    );
  }
}
