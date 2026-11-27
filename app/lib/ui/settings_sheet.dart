import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Space a bottom sheet must leave at its foot: the system navigation bar when there is
/// one (Android draws the app behind it), or the keyboard while it is open.
/// ([MediaQuery.paddingOf] already shrinks as the keyboard comes up, so adding the two
/// gives the right answer in both cases.)
double sheetBottomInset(BuildContext context) =>
    MediaQuery.paddingOf(context).bottom + MediaQuery.viewInsetsOf(context).bottom;

/// A bottom sheet for editing one group of settings. [body] is rebuilt whenever
/// [listenable] changes, so the sheet always shows live values.
Future<void> showSettingsSheet(
  BuildContext context, {
  required String title,
  required Listenable listenable,
  required WidgetBuilder body,
  Widget? leading,
  Widget? trailing,
  bool showDone = true,
}) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) => ListenableBuilder(
      listenable: listenable,
      builder: (ctx, _) {
        final t = Theme.of(ctx);
        return SingleChildScrollView(
          // clear of the system navigation bar (and the keyboard, when it is up)
          padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + sheetBottomInset(ctx)),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  if (leading != null) ...[leading, const SizedBox(width: 12)],
                  Expanded(child: Text(title, style: t.textTheme.titleLarge)),
                  ?trailing,
                ],
              ),
              const SizedBox(height: 12),
              body(ctx),
              if (showDone) ...[
                const SizedBox(height: 20),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('sheet-done'),
                    onPressed: () => Navigator.pop(ctx),
                    child: const Text('Done'),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    ),
  );
}

/// Pick one of a few options from a list. Returns null if dismissed; the result is
/// wrapped so that a chosen value which is itself null can be told from a dismissal.
Future<({T value})?> showChoiceSheet<T>(
  BuildContext context, {
  required String title,
  required List<(T, String)> options,
  required T current,
  String? hint,
}) {
  return showModalBottomSheet<({T value})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) {
      final t = Theme.of(ctx);
      return SingleChildScrollView(
        padding: EdgeInsets.only(bottom: 16 + sheetBottomInset(ctx)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(title, style: t.textTheme.titleLarge),
            ),
            if (hint != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(hint,
                    style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
            for (final (value, label) in options)
              ListTile(
                key: Key('choice-$label'),
                title: Text(label),
                selected: value == current,
                selectedColor: Palette.redTint,
                trailing: value == current ? const Icon(Icons.check) : null,
                onTap: () => Navigator.pop(ctx, (value: value)),
              ),
          ],
        ),
      );
    },
  );
}
