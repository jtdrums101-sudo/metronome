import 'package:flutter/material.dart';

import '../update/updater.dart';

/// The "Updates" row: shows the installed build, checks GitHub for a newer one and installs it.
class UpdateTile extends StatelessWidget {
  const UpdateTile({super.key, required this.controller});
  final UpdateController controller;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: controller,
        builder: (context, _) {
          final t = Theme.of(context);
          final cs = t.colorScheme;
          final c = controller;
          final installed = c.currentBuild == 0 ? 'development build' : 'build ${c.currentBuild}';
          final (String title, String subtitle) = switch (c.state) {
            UpdateState.idle => ('Updates', 'Installed: $installed'),
            UpdateState.checking => ('Checking for updates…', 'Installed: $installed'),
            UpdateState.upToDate => ('You are up to date', 'Installed: $installed'),
            UpdateState.available => ('Update available', 'Build ${c.info!.build} is ready (installed: $installed)'),
            UpdateState.downloading => ('Downloading update…', c.progress == null ? '' : '${(c.progress! * 100).round()}%'),
            UpdateState.error => ('Update problem', c.message ?? ''),
          };
          final note = c.state == UpdateState.available ? c.message : null;
          return Card(
            key: const Key('update-tile'),
            margin: EdgeInsets.zero,
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Icon(Icons.system_update, color: cs.primary),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(title, style: t.textTheme.titleMedium),
                            if (subtitle.isNotEmpty)
                              Text(subtitle, style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      if (c.state == UpdateState.available)
                        FilledButton(
                          key: const Key('update-install'),
                          onPressed: c.install,
                          child: const Text('Update'),
                        )
                      else if (c.state == UpdateState.checking || c.state == UpdateState.downloading)
                        SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 3, value: c.state == UpdateState.downloading ? c.progress : null),
                        )
                      else
                        OutlinedButton(
                          key: const Key('update-check'),
                          onPressed: c.check,
                          child: Text(c.state == UpdateState.error ? 'Retry' : 'Check'),
                        ),
                    ],
                  ),
                  if (note != null) ...[
                    const SizedBox(height: 8),
                    Text(note, style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ],
              ),
            ),
          );
        },
      );
}
