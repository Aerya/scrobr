import '../l10n/strings.dart';

import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api.dart';
import '../core/app_state.dart';
import '../core/app_time.dart';
import '../core/calendar_notification_plan.dart';
import '../core/calendar_notification_sync.dart';
import 'backup_screen.dart';
import '../core/device_auth.dart';
import '../core/fonts.dart';
import '../core/format.dart';
import '../core/nav.dart';
import '../core/theme.dart';
import '../core/tracker_imports.dart';
import '../widgets/common.dart' show EmptyState;
import 'admin_screen.dart';
import 'connections_screen.dart';
import 'home_shortcuts_screen.dart';
import 'notification_test_screen.dart';
import 'time_zone_screen.dart';
import '../core/friendly_error.dart';
import '../widgets/account_sheet.dart';

part 'settings_notifications.dart';

class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen>
    with _SettingsNotificationTiles {
  final _searchCtl = TextEditingController();
  String _query = '';
  bool _showKey = false;

  @override
  void dispose() {
    _searchCtl.dispose();
    super.dispose();
  }

  Widget _tvmazeDiscoveryTile(AppState app) {
    return SwitchListTile(
      title: Text(tr("TVmaze Asian dramas (experimental)")),
      subtitle: Text(
        tr(
          "Adds an airing Korean, Chinese and Japanese drama list to Discover → Shows. Off by default.",
        ),
      ),
      value: app.tvmazeDiscovery,
      onChanged: (value) => app.setTvmazeDiscovery(value),
    );
  }

  Widget _buildSearch() {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 4, 16, 0),
      child: TextField(
        controller: _searchCtl,
        onChanged: (value) => setState(() => _query = value),
        textInputAction: TextInputAction.search,
        autocorrect: false,
        decoration: InputDecoration(
          hintText: tr("Search settings"),
          prefixIcon: const Icon(Icons.search_rounded),
          suffixIcon: _query.isEmpty
              ? null
              : IconButton(
                  tooltip: tr("Clear search"),
                  onPressed: () {
                    _searchCtl.clear();
                    setState(() => _query = '');
                  },
                  icon: const Icon(Icons.close_rounded),
                ),
        ),
      ),
    );
  }

  bool _exporting = false;
  bool _importing = false;

  Future<void> _importData() async {
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['zip'],
    );
    if (picked == null) return;
    Uint8List bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not read the selected file: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
      return;
    }
    setState(() => _importing = true);
    try {
      final response = asMap(
        await ScrobScope.of(context).postMultipart(
          '/export/import',
          field: 'file',
          bytes: bytes,
          filename: picked.name.isEmpty ? 'scrob-export.zip' : picked.name,
          fields: const {
            'watched': 'true',
            'ratings': 'true',
            'collection': 'true',
            'lists': 'true',
            'comments': 'true',
          },
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(response.s('message') ?? tr("Import started")),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not import data: {0}", [friendlyError(e)])),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _importing = false);
    }
  }

  Future<void> _importTracker(String kind) async {
    final isTrakt = kind == 'trakt';
    final picked = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: const ['zip', 'json', 'csv'],
    );
    if (picked == null) return;
    Uint8List bytes;
    try {
      bytes = await picked.readAsBytes();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not read the selected file: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
      return;
    }
    try {
      final response = asMap(
        await ScrobScope.of(context).postMultipart(
          isTrakt ? traktImportPath : yamtrackImportPath,
          field: 'file',
          bytes: bytes,
          filename: picked.name.isEmpty
              ? (isTrakt ? 'trakt-export.zip' : 'yamtrack-export.zip')
              : picked.name,
          fields: isTrakt ? traktImportFields : yamtrackImportFields,
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              response.s('message') ??
                  (isTrakt
                      ? tr("Trakt import started")
                      : tr("Yamtrack import started")),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not import {0}: {1}", [kind, friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _bingebasePush() async {
    try {
      final response = asMap(
        await ScrobScope.of(context).post(bingebasePushPath),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              response.s('message') ?? tr("Bingebase push complete"),
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not push to Bingebase: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _exportData() async {
    setState(() => _exporting = true);
    try {
      final app = ScrobScope.of(context);
      final bytes = await app.getBytes('/export/data');
      final dir = await getTemporaryDirectory();
      final stamp = DateTime.now().toIso8601String().replaceAll(
        RegExp(r'[:.]'),
        '-',
      );
      final file = File('${dir.path}/scrob-export-$stamp.zip');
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
          files: [XFile(file.path, mimeType: 'application/zip')],
          subject: tr("Scrob data export"),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not export data: {0}", [friendlyError(e)])),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _set(String key, dynamic value) async {
    final app = ScrobScope.of(context);
    try {
      await app.updateSettings({key: value});
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not save setting: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _changePassword() async {
    final app = ScrobScope.of(context);
    final current = TextEditingController();
    final next = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Change password")),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: current,
              obscureText: true,
              decoration: InputDecoration(labelText: tr("Current password")),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: next,
              obscureText: true,
              decoration: InputDecoration(labelText: tr("New password")),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Save")),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        await app.post('/auth/change-password', {
          'current_password': current.text,
          'new_password': next.text,
        });
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(tr("Password changed"))));
        }
      } on ApiException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    }
    current.dispose();
    next.dispose();
  }

  Future<void> _changeEmail() async {
    final app = ScrobScope.of(context);
    final email = TextEditingController();
    final password = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Change email")),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: email,
              keyboardType: TextInputType.emailAddress,
              decoration: InputDecoration(labelText: tr("New email")),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: password,
              obscureText: true,
              decoration: InputDecoration(labelText: tr("Current password")),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Save")),
          ),
        ],
      ),
    );
    if (ok == true) {
      try {
        final result = asMap(
          await app.post('/auth/change-email', {
            'new_email': email.text.trim(),
            'current_password': password.text,
          }),
        );
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                result.s('message') ??
                    tr("Check your inbox to confirm the change."),
              ),
            ),
          );
        }
      } on ApiException catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(e.message)));
        }
      }
    }
    email.dispose();
    password.dispose();
  }

  Future<void> _regenerateKey() async {
    final app = ScrobScope.of(context);
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Regenerate API key?")),
        content: Text(
          tr("Any script or integration using the old key will stop working."),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(tr("Regenerate")),
          ),
        ],
      ),
    );
    if (ok != true) return;
    try {
      await app.post('/auth/api-key/regenerate');
      await app.refresh();
      if (mounted) {
        setState(() => _showKey = true);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("API key regenerated"))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not regenerate key: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _setup2fa() async {
    final app = ScrobScope.of(context);
    try {
      final setup = asMap(await app.post('/auth/2fa/setup'));
      final secret = setup.s('secret') ?? '';
      final code = TextEditingController();
      final ok = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr("Set up 2FA")),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  tr(
                    "Add this secret to your authenticator app, then enter the 6-digit code.",
                  ),
                  style: TextStyle(fontSize: 12, color: kMuted),
                ),
                const SizedBox(height: 8),
                SelectableText(
                  secret,
                  style: const TextStyle(
                    fontFamily: 'monospace',
                    fontSize: 14,
                    letterSpacing: 1,
                  ),
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: code,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: tr("6-digit code")),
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
              child: Text(tr("Enable")),
            ),
          ],
        ),
      );
      if (ok == true) {
        final result = asMap(
          await app.post('/auth/2fa/enable', {
            'secret': secret,
            'code': code.text.trim(),
          }),
        );
        await app.refresh();
        final codes = result.maps('codes');
        if (mounted) {
          await showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              title: Text(tr("2FA enabled")),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr("Save these backup codes somewhere safe."),
                      style: TextStyle(fontSize: 12, color: kMuted),
                    ),
                    const SizedBox(height: 8),
                    ...codes.map(
                      (c) => SelectableText(
                        c.s('code') ?? c.toString(),
                        style: const TextStyle(
                          fontFamily: 'monospace',
                          fontSize: 13,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              actions: [
                FilledButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text(tr("Done")),
                ),
              ],
            ),
          );
        }
      }
      code.dispose();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not set up 2FA: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Future<void> _disable2fa() async {
    final app = ScrobScope.of(context);
    final code = TextEditingController();
    final ok = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Disable 2FA")),
        content: TextField(
          controller: code,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(labelText: tr("6-digit code")),
        ),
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
    if (ok == true) {
      try {
        await app.post('/auth/2fa/disable', {'code': code.text.trim()});
        await app.refresh();
        if (mounted) {
          ScaffoldMessenger.of(context)
              .showSnackBar(SnackBar(content: Text(tr("2FA disabled"))));
        }
      } catch (e) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr("Could not disable 2FA: {0}", [friendlyError(e)]),
              ),
            ),
          );
        }
      }
    }
    code.dispose();
  }

  Future<void> _approveDevice() async {
    final app = ScrobScope.of(context);
    final code = TextEditingController();
    final entered = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr("Approve device login")),
        content: TextField(
          controller: code,
          autofocus: true,
          textCapitalization: TextCapitalization.characters,
          decoration: InputDecoration(
            labelText: tr("Device code"),
            hintText: tr("Shown on the other device"),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: Text(tr("Cancel")),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, code.text),
            child: Text(tr("Check")),
          ),
        ],
      ),
    );
    code.dispose();
    final normalized = normalizeDeviceCode(entered ?? '');
    if (normalized.isEmpty || !mounted) return;
    try {
      final pending = asMap(
        await app.get('/auth/device/pending', {'user_code': normalized}),
      );
      if (!mounted) return;
      final allowed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr("Approve this device?")),
          content: Text(
            tr("{0}\nScope: {1}", [
              pending.s('client_name') ?? 'Unknown client',
              pending.s('scope') ?? 'unknown',
            ]),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: Text(tr("Deny")),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: Text(tr("Approve")),
            ),
          ],
        ),
      );
      if (allowed == null || !mounted) return;
      await app.post(
        '/auth/device/approve',
        deviceApproveBody(userCode: normalized, approve: allowed),
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(allowed ? tr("Device approved") : tr("Device denied")),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not check device code: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _deviceGrants() async {
    final app = ScrobScope.of(context);
    try {
      final grants = asMaps(await app.get('/auth/device/grants'));
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        builder: (context) => SafeArea(
          child: grants.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(tr("No connected apps.")),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: grants.length,
                  itemBuilder: (context, index) {
                    final grant = grants[index];
                    final id = grant.i('id');
                    return ListTile(
                      leading: const Icon(Icons.phonelink_lock_outlined),
                      title: Text(grant.s('client_name') ?? ''),
                      subtitle: Text(
                        tr("{0} · approved {1}", [
                          grant.s('scope') ?? '',
                          fmtDate(
                            grant.s('approved_at') ?? grant.s('created_at'),
                          ),
                        ]),
                        style: const TextStyle(fontSize: 10),
                      ),
                      trailing: TextButton(
                        onPressed: id == null
                            ? null
                            : () async {
                                await app.delete('/auth/device/grants/$id');
                                if (context.mounted) Navigator.pop(context);
                              },
                        child: Text(tr("Revoke")),
                      ),
                    );
                  },
                ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not load connected apps: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _openWebConnections() async {
    final app = ScrobScope.of(context);
    final uri = Uri.parse('${app.server}/connections');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr("Could not open the web settings"))),
        );
      }
    }
  }

  Future<void> _openWebUi() async {
    final app = ScrobScope.of(context);
    final uri = Uri.parse(app.server);
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr("Could not open the web UI"))),
        );
      }
    }
  }

  Future<void> _openWebSettings() async {
    final app = ScrobScope.of(context);
    final uri = Uri.parse('${app.server}/settings');
    if (!await launchUrl(uri, mode: LaunchMode.externalApplication)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(tr("Could not open the web settings"))),
        );
      }
    }
  }

  Future<void> _syncStatus() async {
    try {
      final data = await ScrobScope.of(context).get('/sync/status');
      final jobs = asMaps(data);
      if (!mounted) return;
      await showModalBottomSheet<void>(
        context: context,
        builder: (context) => SafeArea(
          child: jobs.isEmpty
              ? Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(tr("No sync jobs yet.")),
                )
              : ListView.builder(
                  padding: const EdgeInsets.all(12),
                  itemCount: jobs.length,
                  itemBuilder: (context, index) {
                    final job = jobs[index];
                    final total = job.i('total_items') ?? 0;
                    final done = job.i('processed_items') ?? 0;
                    return ListTile(
                      leading: Icon(
                        job.s('status') == 'running'
                            ? Icons.sync_rounded
                            : job.s('status') == 'completed'
                            ? Icons.check_circle_outline_rounded
                            : Icons.error_outline_rounded,
                      ),
                      title: Text(
                        '${job.s('source') ?? ''} · ${job.s('status') ?? ''}',
                      ),
                      subtitle: Text(
                        total > 0 ? '$done / $total' : job.s('message') ?? '',
                        style: const TextStyle(fontSize: 10),
                      ),
                    );
                  },
                ),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              tr("Could not load sync status: {0}", [friendlyError(e)]),
            ),
          ),
        );
      }
    }
  }

  Future<void> _sync(String path) async {
    final app = ScrobScope.of(context);
    try {
      await app.post(path);
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(tr("Sync started"))));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(tr("Could not start sync: {0}", [friendlyError(e)])),
          ),
        );
      }
    }
  }

  Future<void> _chooseLanguage() async {
    final app = ScrobScope.of(context);
    final selected = await showModalBottomSheet<String>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(tr("App language")),
              subtitle: Text(
                tr(
                  "Choose the interface language. Media titles and descriptions keep their server language.",
                ),
              ),
            ),
            for (final code in const ['system', 'en', 'fr'])
              ListTile(
                title: Text(
                  code == 'fr'
                      ? 'Français'
                      : code == 'en'
                      ? 'English'
                      : tr("System language"),
                ),
                trailing: app.languageCode == code
                    ? const Icon(Icons.check)
                    : null,
                onTap: () => Navigator.pop(context, code),
              ),
          ],
        ),
      ),
    );
    if (selected != null) await app.setLanguage(selected);
  }

  Future<void> _chooseFont() async {
    final app = ScrobScope.of(context);
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                tr("Font"),
                style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
              ),
            ),
            for (final font in appFonts)
              ListTile(
                title: Text(
                  font.label,
                  style: font.family == null
                      ? null
                      : TextStyle(fontFamily: font.family),
                ),
                subtitle: Text(
                  font.family == null
                      ? tr("Default app font")
                      : 'Allo by Josh Puckett',
                ),
                trailing: app.fontId == font.id
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(sheetContext, font.id),
              ),
          ],
        ),
      ),
    );
    if (selected != null) await app.setFont(selected);
  }

  Future<void> _chooseAccent({required bool solid}) async {
    final app = ScrobScope.of(context);
    final selected = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                solid ? tr("Solid buttons") : tr("Gradient highlight"),
                style: const TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            if (solid)
              ListTile(
                leading: const Icon(Icons.sync_rounded),
                title: Text(tr("Match highlight")),
                subtitle: Text(tr("Use the same preset as gradients")),
                trailing: app.accentSolidId == null
                    ? const Icon(Icons.check_rounded)
                    : null,
                onTap: () => Navigator.pop(sheetContext, 'match'),
              ),
            for (final preset in accentPresets)
              ListTile(
                leading: Container(
                  width: 38,
                  height: 38,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: solid ? preset.solid : null,
                    gradient: solid
                        ? null
                        : LinearGradient(
                            begin: Alignment.topLeft,
                            end: Alignment.bottomRight,
                            colors: [preset.primary, preset.gradientEnd],
                          ),
                  ),
                ),
                title: Text(preset.name),
                trailing:
                    (solid
                        ? app.accentSolidId == preset.id
                        : preset.id == app.accentId)
                    ? Icon(
                        Icons.check_rounded,
                        color: solid ? preset.solid : preset.primary,
                      )
                    : null,
                onTap: () => Navigator.pop(sheetContext, preset.id),
              ),
          ],
        ),
      ),
    );
    if (selected == null) return;
    if (solid) {
      await app.setSolidAccent(selected == 'match' ? null : selected);
    } else {
      await app.setAccent(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    final app = ScrobScope.of(context);
    if (app.isApiKeyMode) {
      return Scaffold(
        appBar: AppBar(title: Text(tr("Settings"))),
        body: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: kSurface,
                borderRadius: BorderRadius.circular(14),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.key_rounded, color: kAccent),
                      SizedBox(width: 8),
                      Text(
                        tr("API-key session"),
                        style: TextStyle(
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),
                  Text(
                    tr(
                      "Account settings, connections and integrations need a password login. You can still browse, track and use the web UI.",
                    ),
                    style: TextStyle(fontSize: 12, color: kMuted, height: 1.4),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            ListTile(
              leading: const Icon(Icons.public_rounded),
              title: Text(tr("Open Scrob web UI")),
              subtitle: Text(app.server),
              trailing: const Icon(Icons.open_in_new_rounded, size: 16),
              onTap: _openWebUi,
            ),
            ListTile(
              leading: const Icon(Icons.dns_outlined),
              title: Text(tr("Connections on web")),
              trailing: const Icon(Icons.open_in_new_rounded, size: 16),
              onTap: _openWebConnections,
            ),
            SwitchListTile(
              title: Text(tr("Show Library tab")),
              subtitle: Text(tr("Adds Library to the bottom navigation")),
              value: app.showLibraryTab,
              onChanged: (v) => app.setShowLibraryTab(v),
            ),
            ListTile(
              leading: const Icon(Icons.language),
              title: Text(tr("App language")),
              subtitle: Text(
                app.languageCode == 'fr'
                    ? 'Français'
                    : app.languageCode == 'en'
                    ? 'English'
                    : tr("System language"),
              ),
              onTap: _chooseLanguage,
            ),
            _tvmazeDiscoveryTile(app),
            _Section(tr("Notifications")),
            ..._notificationTiles(app),
            ListTile(
              leading: const Icon(Icons.info_outline_rounded),
              title: const Text('Scrobr'),
              subtitle: Text(tr("API-key session")),
              onTap: () => openAbout(context),
            ),
          ],
        ),
      );
    }
    final settings = app.settings ?? const <String, dynamic>{};
    final me = app.me ?? const <String, dynamic>{};

    return Scaffold(
      appBar: AppBar(title: Text(tr("Settings"))),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 28),
        children: [
          _buildSearch(),
          ...groupSettingsTiles(
            context,
            _filterSettings([
              if (app.isApiKeyMode)
                Container(
                  margin: const EdgeInsets.all(16),
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: kSurface,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    tr(
                      "API-key sessions cannot change account settings. Sign in with a password for this screen.",
                    ),
                    style: TextStyle(fontSize: 12, color: kMuted),
                  ),
                ),
              if (!app.isApiKeyMode) ...[
                _Section(tr("Account")),
                ListTile(
                  leading: const Icon(Icons.person_outline_rounded),
                  title: Text(me.s('display_name') ?? me.s('username') ?? ''),
                  subtitle: Text(me.s('email') ?? ''),
                ),
                ListTile(
                  leading: const Icon(Icons.switch_account_rounded),
                  title: Text(tr("Switch account")),
                  subtitle: Text(
                    app.accounts.length <= 1
                        ? tr("Add another Scrob account")
                        : tr("{0} saved accounts", [app.accounts.length]),
                  ),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => showAccountSwitcher(context),
                ),
                ListTile(
                  leading: const Icon(Icons.key_rounded),
                  title: Text(tr("API key")),
                  subtitle: Text(
                    _showKey ? (me.s('api_key') ?? '') : '••••••••••••••••',
                    style: const TextStyle(
                      fontFamily: 'monospace',
                      fontSize: 11,
                    ),
                  ),
                  trailing: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        onPressed: () => setState(() => _showKey = !_showKey),
                        icon: Icon(
                          _showKey
                              ? Icons.visibility_off_outlined
                              : Icons.visibility_outlined,
                        ),
                      ),
                      IconButton(
                        onPressed: _regenerateKey,
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.lock_outline_rounded),
                  title: Text(tr("Change password")),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _changePassword,
                ),
                ListTile(
                  leading: const Icon(Icons.mail_outline_rounded),
                  title: Text(tr("Change email")),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _changeEmail,
                ),
                ListTile(
                  leading: const Icon(Icons.archive_outlined),
                  title: Text(tr("Export my data")),
                  subtitle: Text(
                    tr(
                      "ZIP of history, ratings, collection, lists and comments",
                    ),
                  ),
                  trailing: _exporting
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.ios_share_rounded),
                  onTap: _exporting ? null : _exportData,
                ),
                ListTile(
                  leading: const Icon(Icons.unarchive_outlined),
                  title: Text(tr("Import data")),
                  subtitle: Text(tr("Restore a Scrob ZIP export")),
                  trailing: _importing
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.file_open_outlined),
                  onTap: _importing ? null : _importData,
                ),
                ListTile(
                  leading: const Icon(Icons.security_rounded),
                  title: Text(tr("Two-factor authentication")),
                  subtitle: Text(
                    me.b('totp_enabled') ? tr("Enabled") : tr("Disabled"),
                  ),
                  trailing: Switch(
                    value: me.b('totp_enabled'),
                    onChanged: (value) {
                      if (value) {
                        _setup2fa();
                      } else {
                        _disable2fa();
                      }
                    },
                  ),
                ),
                ListTile(
                  leading: const Icon(Icons.phonelink_lock_outlined),
                  title: Text(tr("Connected apps")),
                  subtitle: Text(tr("Device grants with access to your data")),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _deviceGrants,
                ),
                ListTile(
                  leading: const Icon(Icons.verified_user_outlined),
                  title: Text(tr("Approve device login")),
                  subtitle: Text(tr("Enter the code shown on a new device")),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: _approveDevice,
                ),
                ListTile(
                  leading: const Icon(Icons.logout_rounded, color: kDanger),
                  title: Text(tr("Sign out"), style: TextStyle(color: kDanger)),
                  onTap: () async {
                    final ok = await showDialog<bool>(
                      context: context,
                      builder: (context) => AlertDialog(
                        title: Text(tr("Sign out?")),
                        actions: [
                          TextButton(
                            onPressed: () => Navigator.pop(context, false),
                            child: Text(tr("Cancel")),
                          ),
                          FilledButton(
                            onPressed: () => Navigator.pop(context, true),
                            child: Text(tr("Sign out")),
                          ),
                        ],
                      ),
                    );
                    if (ok == true) await signOut(context);
                  },
                ),
              ],
              if (!app.isApiKeyMode) ...[
                _Section(tr("Navigation")),
                SwitchListTile(
                  title: Text(tr("Show Library tab")),
                  subtitle: Text(
                    tr(
                      "Adds Library to the bottom navigation (off by default)",
                    ),
                  ),
                  value: app.showLibraryTab,
                  onChanged: (v) => app.setShowLibraryTab(v),
                ),
                _Section(tr("Preferences")),
                _tvmazeDiscoveryTile(app),
                SwitchListTile(
                  title: Text(tr("Blur explicit artwork")),
                  value: settings.b('blur_explicit'),
                  onChanged: (v) => _set('blur_explicit', v),
                ),
                SwitchListTile(
                  title: Text(tr("24-hour time")),
                  value: settings.b('time_format_24h'),
                  onChanged: (v) => _set('time_format_24h', v),
                ),
                SwitchListTile(
                  title: Text(tr("Prompt to rate movies after watching")),
                  value: settings.b('rate_prompt_movies'),
                  onChanged: (v) => _set('rate_prompt_movies', v),
                ),
                SwitchListTile(
                  title: Text(tr("Prompt to rate episodes after watching")),
                  value: settings.b('rate_prompt_episodes'),
                  onChanged: (v) => _set('rate_prompt_episodes', v),
                ),
                SwitchListTile(
                  title: Text(tr("Show play button")),
                  value: settings.b('show_play_button'),
                  onChanged: (v) => _set('show_play_button', v),
                ),
                SwitchListTile(
                  title: Text(tr("Shuffle Next Up")),
                  value: settings.b('shuffle_next_up'),
                  onChanged: (v) => _set('shuffle_next_up', v),
                ),
                SwitchListTile(
                  title: Text(tr("Minimalist Next Up")),
                  value: settings.b('minimalist_next_up'),
                  onChanged: (v) => _set('minimalist_next_up', v),
                ),
                SwitchListTile(
                  title: Text(tr("Hide watched from Recently Added")),
                  value: settings.b('hide_watched_from_recently_added'),
                  onChanged: (v) => _set('hide_watched_from_recently_added', v),
                ),
                SwitchListTile(
                  title: Text(tr("Condense history by show")),
                  value: settings.b('condense_history_by_show'),
                  onChanged: (v) => _set('condense_history_by_show', v),
                ),
              ],
              _Section(tr("Appearance")),
              ListTile(
                leading: const Icon(Icons.language),
                title: Text(tr("App language")),
                subtitle: Text(
                  app.languageCode == 'fr'
                      ? 'Français'
                      : app.languageCode == 'en'
                      ? 'English'
                      : tr("System language"),
                ),
                onTap: _chooseLanguage,
              ),
              ListTile(
                leading: const Icon(Icons.palette_outlined),
                title: Text(tr("Gradient highlight")),
                subtitle: Text(accentById(app.accentId).name),
                trailing: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: kAccentGradient,
                  ),
                ),
                onTap: () => _chooseAccent(solid: false),
              ),
              ListTile(
                leading: const Icon(Icons.smart_button_outlined),
                title: Text(tr("Solid buttons")),
                subtitle: Text(
                  app.accentSolidId == null
                      ? tr("Matches highlight")
                      : accentById(app.accentSolidId).name,
                ),
                trailing: Container(
                  width: 34,
                  height: 34,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: kAccentSolid,
                  ),
                ),
                onTap: () => _chooseAccent(solid: true),
              ),
              ListTile(
                leading: const Icon(Icons.text_fields_rounded),
                title: Text(tr("Font")),
                subtitle: Text(appFontById(app.fontId).label),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _chooseFont,
              ),
              ListTile(
                leading: const Icon(Icons.public_rounded),
                title: Text(tr("Time zone")),
                subtitle: Text(AppTime.label),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => pushScreen(context, const TimeZoneScreen()),
              ),
              _Section(tr("Home")),
              ListTile(
                leading: const Icon(Icons.dashboard_customize_outlined),
                title: Text(tr("Home shortcuts")),
                subtitle: Text(tr("Reorder or hide the quick links")),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => pushScreen(context, const HomeShortcutsScreen()),
              ),
              _Section(tr("Notifications")),
              ..._notificationTiles(app),
              _Section(tr("Library")),
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(tr("Connections")),
                subtitle: const Text(
                  'Jellyfin, Plex, Emby, Nuvio, Stremio, Arvio',
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => pushScreen(context, const ConnectionsScreen()),
              ),
              ListTile(
                leading: const Icon(Icons.sync_rounded),
                title: Text(tr("Sync status")),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _syncStatus,
              ),
              ListTile(
                leading: const Icon(Icons.import_export_rounded),
                title: Text(tr("Export / import data")),
                subtitle: Text(tr("Opens the Scrob web settings")),
                trailing: const Icon(Icons.open_in_new_rounded, size: 16),
                onTap: _openWebSettings,
              ),
              _Section(tr("Integrations")),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('Trakt'),
                subtitle: Text(
                  settings.b('trakt_connected')
                      ? tr("Connected")
                      : tr("Not connected"),
                ),
                trailing: settings.b('trakt_connected')
                    ? PopupMenuButton<String>(
                        onSelected: (value) => _sync('/trakt/$value'),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'sync',
                            child: Text(tr("Sync now")),
                          ),
                          PopupMenuItem(
                            value: 'push',
                            child: Text(tr("Push now")),
                          ),
                        ],
                      )
                    : TextButton(
                        onPressed: _openWebConnections,
                        child: Text(tr("Manage on web")),
                      ),
              ),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('Simkl'),
                subtitle: Text(
                  settings.b('simkl_connected')
                      ? tr("Connected")
                      : tr("Not connected"),
                ),
                trailing: settings.b('simkl_connected')
                    ? PopupMenuButton<String>(
                        onSelected: (value) => _sync('/simkl/$value'),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'sync',
                            child: Text(tr("Sync now")),
                          ),
                          PopupMenuItem(
                            value: 'push',
                            child: Text(tr("Push now")),
                          ),
                        ],
                      )
                    : TextButton(
                        onPressed: _openWebConnections,
                        child: Text(tr("Manage on web")),
                      ),
              ),
              ListTile(
                leading: const Icon(Icons.link_rounded),
                title: const Text('MDBList'),
                subtitle: Text(
                  settings.b('mdblist_connected')
                      ? tr("Connected")
                      : tr("Not connected"),
                ),
                trailing: settings.b('mdblist_connected')
                    ? PopupMenuButton<String>(
                        onSelected: (value) => _sync('/mdblist/$value'),
                        itemBuilder: (_) => [
                          PopupMenuItem(
                            value: 'sync',
                            child: Text(tr("Sync now")),
                          ),
                          PopupMenuItem(
                            value: 'push',
                            child: Text(tr("Push now")),
                          ),
                        ],
                      )
                    : TextButton(
                        onPressed: _openWebConnections,
                        child: Text(tr("Connect")),
                      ),
              ),
              ListTile(
                leading: const Icon(Icons.file_upload_outlined),
                title: Text(tr("Import from Trakt")),
                subtitle: Text(tr("Upload a Trakt export file")),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _importTracker('trakt'),
              ),
              ListTile(
                leading: const Icon(Icons.file_upload_outlined),
                title: Text(tr("Import from Yamtrack")),
                subtitle: Text(tr("Upload a Yamtrack export file")),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => _importTracker('yamtrack'),
              ),
              ListTile(
                leading: const Icon(Icons.settings_input_antenna_rounded),
                title: const Text('Kodi / webhooks'),
                subtitle: Text(
                  tr("Configure media-server webhooks on the web"),
                ),
                trailing: const Icon(Icons.open_in_new_rounded, size: 16),
                onTap: _openWebConnections,
              ),
              ListTile(
                leading: const Icon(Icons.webhook_rounded),
                title: const Text('Bingebase'),
                subtitle: Text(tr("Webhook setup opens the web settings")),
                trailing: TextButton(
                  onPressed: _bingebasePush,
                  child: Text(tr("Push now")),
                ),
                onTap: _openWebConnections,
              ),
              if (app.isAdmin) ...[
                _Section(tr("Administration")),
                ListTile(
                  leading: const Icon(Icons.backup_outlined),
                  title: Text(tr("Automatic backups")),
                  subtitle: Text(tr("Scheduled local .bak backups")),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => pushScreen(context, const BackupScreen()),
                ),
                ListTile(
                  leading: const Icon(Icons.admin_panel_settings_outlined),
                  title: Text(tr("Admin panel")),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () => pushScreen(context, const AdminScreen()),
                ),
              ],
              _Section(tr("About")),
              ListTile(
                leading: const Icon(Icons.public_rounded),
                title: Text(tr("Open Scrob web UI")),
                subtitle: Text(app.server),
                trailing: const Icon(Icons.open_in_new_rounded, size: 16),
                onTap: _openWebUi,
              ),
              ListTile(
                leading: const Icon(Icons.info_outline_rounded),
                title: const Text('Scrobr'),
                subtitle: Text(app.server),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => openAbout(context),
              ),
              ListTile(
                leading: const Icon(Icons.bug_report_outlined),
                title: Text(tr("Copy diagnostics")),
                subtitle: Text(
                  tr("Server, account, queue and notification state"),
                ),
                onTap: () async {
                  const version = String.fromEnvironment(
                    'APP_VERSION',
                    defaultValue: 'dev',
                  );
                  final text = [
                    'Scrobr $version',
                    tr("Server: {0}", [app.server]),
                    tr("User: {0} ({1})", [
                      app.displayName,
                      app.userId ?? 'no id',
                    ]),
                    tr("API-key mode: {0}", [app.isApiKeyMode]),
                    tr("Queued watches: {0}", [app.watchPendingCount]),
                    tr("Watch sync error: {0}", [app.watchSyncError ?? 'none']),
                    tr("Session error: {0}", [app.sessionError ?? 'none']),
                    tr("Notifications: {0}", [app.calendarNotifications]),
                  ].join('\n');
                  await Clipboard.setData(ClipboardData(text: text));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(content: Text(tr("Diagnostics copied"))),
                    );
                  }
                },
              ),
            ], _query),
          ),
        ],
      ),
    );
  }
}

/// Filters the flat settings list by a search query. A tile matches on its
/// title or subtitle; matching a section name keeps that whole section. Section
/// headers only appear above tiles that survive.
List<Widget> _filterSettings(List<Widget> items, String query) {
  final words = query
      .trim()
      .toLowerCase()
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .toList();
  if (words.isEmpty) return items;

  String textOf(Widget? w) =>
      w is Text ? (w.data ?? w.textSpan?.toPlainText() ?? '') : '';
  bool allIn(String text) => words.every((word) => text.contains(word));

  final out = <Widget>[];
  _Section? pending;
  var sectionMatches = false;
  for (final w in items) {
    if (w is _Section) {
      pending = w;
      sectionMatches = allIn(w.title.toLowerCase());
      continue;
    }
    Widget? title;
    Widget? subtitle;
    if (w is ListTile) {
      title = w.title;
      subtitle = w.subtitle;
    } else if (w is SwitchListTile) {
      title = w.title;
      subtitle = w.subtitle;
    } else {
      continue;
    }
    final text = '${textOf(title)} ${textOf(subtitle)}'.toLowerCase();
    if (sectionMatches || allIn(text)) {
      if (pending != null) {
        out.add(pending);
        pending = null;
      }
      out.add(w);
    }
  }
  if (out.isEmpty) {
    return [
      Padding(
        padding: EdgeInsets.only(top: 40),
        child: EmptyState(
          title: tr("No matching settings"),
          body: tr(
            "Try a different word, e.g. \"password\", \"backup\" or \"theme\".",
          ),
          icon: Icons.search_off_rounded,
        ),
      ),
    ];
  }
  return out;
}

class _Section extends StatelessWidget {
  const _Section(this.title);

  final String title;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 22, 16, 8),
      child: Row(
        children: [
          Container(
            width: 3,
            height: 12,
            decoration: BoxDecoration(
              gradient: kAccentGradient,
              borderRadius: BorderRadius.circular(2),
            ),
          ),
          const SizedBox(width: 8),
          Text(
            title.toUpperCase(),
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w800,
              letterSpacing: 1.3,
              color: kMuted,
            ),
          ),
        ],
      ),
    );
  }
}

/// Packs consecutive ListTile / SwitchListTile widgets into one rounded card
/// with hairline dividers. Any other widget passes through untouched and ends
/// the current card, so section headers and banners keep their own layout.
List<Widget> groupSettingsTiles(BuildContext context, List<Widget> items) {
  final out = <Widget>[];
  final buffer = <Widget>[];

  void flush() {
    if (buffer.isEmpty) return;
    final rows = <Widget>[];
    for (var i = 0; i < buffer.length; i++) {
      if (i > 0) rows.add(const Divider(height: 1, indent: 56));
      rows.add(buffer[i]);
    }
    out.add(
      Container(
        margin: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(kRadiusLg),
          border: Border.all(color: kBorder),
        ),
        child: Material(
          color: kSurface,
          borderRadius: BorderRadius.circular(kRadiusLg),
          clipBehavior: Clip.antiAlias,
          child: Theme(
            data: Theme.of(context).copyWith(
              listTileTheme: ListTileThemeData(
                iconColor: kAccentSoft,
                contentPadding: EdgeInsets.symmetric(horizontal: 16),
              ),
            ),
            child: Column(children: List<Widget>.of(rows)),
          ),
        ),
      ),
    );
    buffer.clear();
  }

  for (final w in items) {
    if (w is ListTile || w is SwitchListTile) {
      buffer.add(w);
    } else {
      flush();
      out.add(w);
    }
  }
  flush();
  return out;
}
