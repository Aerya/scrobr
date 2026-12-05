import '../l10n/strings.dart';

import 'package:material_ui/material_ui.dart';

import '../core/friendly_error.dart';
import 'common.dart';

/// Shared async section with loading, error/retry and empty states. Screens
/// only provide the data and the success builder.
class AsyncSection<T> extends StatelessWidget {
  const AsyncSection({
    super.key,
    required this.future,
    required this.builder,
    this.loading,
    this.empty,
    this.onRetry,
  });

  final Future<T>? future;
  final Widget Function(BuildContext context, T data) builder;
  final Widget? loading;
  final Widget? empty;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    Localizations.localeOf(context);
    return FutureBuilder<T>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return loading ?? const Center(child: CircularProgressIndicator());
        }
        if (snapshot.hasError) {
          return ErrorView(
            message: friendlyError(snapshot.error),
            onRetry: onRetry,
          );
        }
        final data = snapshot.data;
        if (data == null) {
          return empty ?? EmptyState(title: tr("Nothing here yet"));
        }
        return builder(context, data);
      },
    );
  }
}
