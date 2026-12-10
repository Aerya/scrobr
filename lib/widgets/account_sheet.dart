import 'package:material_ui/material_ui.dart' hide Text;

import '../core/allo_typography.dart';
import '../core/app_state.dart';
import '../core/friendly_error.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import 'common.dart';

/// Shared account switcher used by the shell, Settings and Profile. Keeping it
/// in one place makes the action discoverable instead of long-press-only.
Future<void> showAccountSwitcher(BuildContext context) async {
  final app = ScrobScope.read(context);
  await showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (sheetContext) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        padding: const EdgeInsets.only(bottom: 12),
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(20, 4, 20, 8),
            child: Text(
              tr("Accounts"),
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
          for (final account in app.accounts)
            ListTile(
              leading: UserAvatar(
                url: account.userId == null
                    ? null
                    : app.imageUrl('/profile/avatar/${account.userId}'),
                name: account.name,
                size: 38,
              ),
              title: Text(account.name),
              subtitle: Text(
                Uri.tryParse(account.server)?.host ?? account.server,
              ),
              trailing: account.key == app.currentAccountKey
                  ? Icon(Icons.check_rounded, color: kAccent)
                  : null,
              onTap: () async {
                Navigator.pop(sheetContext);
                try {
                  await app.switchAccount(account);
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          tr("Could not switch account: {0}", [
                            friendlyError(error),
                          ]),
                        ),
                      ),
                    );
                  }
                }
              },
            ),
          const Divider(height: 1),
          ListTile(
            leading: Icon(Icons.person_add_alt_1_rounded, color: kAccent),
            title: Text(tr("Add account")),
            subtitle: Text(tr("Sign in to another Scrob account")),
            onTap: () async {
              Navigator.pop(sheetContext);
              await app.addAccount();
            },
          ),
        ],
      ),
    ),
  );
}
