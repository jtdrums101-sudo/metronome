import 'package:flutter/material.dart';

import '../engine/models.dart';
import '../state/decay_scale.dart';
import '../state/metronome_controller.dart';

/// Per-role sound choice with pitch, decay and volume.
class SoundsPage extends StatelessWidget {
  const SoundsPage({super.key, required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) => Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 560),
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              Text('Sounds', style: t.textTheme.headlineMedium),
              const SizedBox(height: 4),
              Text(
                'Each part of the click has its own sound, pitch, decay and volume.',
                style: t.textTheme.bodyMedium
                    ?.copyWith(color: t.colorScheme.onSurfaceVariant),
              ),
              const SizedBox(height: 16),
              for (final r in SoundRole.values) ...[
                _RoleCard(controller: controller, role: r),
                const SizedBox(height: 12),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _RoleCard extends StatelessWidget {
  const _RoleCard({required this.controller, required this.role});
  final MetronomeController controller;
  final SoundRole role;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = controller.role(role);
    final sounds = controller.library.entries;
    void update(RoleSettings n) => controller.updateRole(role, n);

    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(role.label, style: t.textTheme.titleMedium),
                      Text(role.hint,
                          style: t.textTheme.bodySmall
                              ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                    ],
                  ),
                ),
                IconButton.filledTonal(
                  key: Key('preview-${role.name}'),
                  tooltip: 'Preview ${role.label}',
                  onPressed: () => controller.previewRole(role),
                  icon: const Icon(Icons.volume_up),
                ),
              ],
            ),
            const SizedBox(height: 8),
            DropdownMenu<int>(
              key: ValueKey('sound-${role.name}-${s.soundId}'),
              initialSelection: s.soundId,
              expandedInsets: EdgeInsets.zero,
              label: const Text('Sound'),
              dropdownMenuEntries: [
                for (final e in sounds)
                  DropdownMenuEntry(value: e.engineId, label: e.name),
              ],
              onSelected: (v) {
                if (v == null) return;
                update(s.copyWith(soundId: v));
                controller.previewRole(role);
              },
            ),
            _LabeledSlider(
              label: 'Pitch',
              value: s.semitones,
              min: -12,
              max: 12,
              divisions: 24,
              text: '${s.semitones > 0 ? '+' : ''}${s.semitones.round()} st',
              onChanged: (v) => update(s.copyWith(semitones: v)),
              onChangeEnd: (_) => controller.previewRole(role),
            ),
            _LabeledSlider(
              key: Key('decay-${role.name}'),
              label: 'Decay',
              value: decayMsToSlider(s.decayMs),
              min: 0,
              max: 1,
              divisions: 20,
              text: decayLabel(s.decayMs),
              onChanged: (v) => update(s.copyWith(decayMs: sliderToDecayMs(v))),
              onChangeEnd: (_) => controller.previewRole(role),
            ),
            _LabeledSlider(
              label: 'Volume',
              value: s.gain,
              min: 0,
              max: 1.5,
              divisions: 30,
              text: '${(s.gain * 100).round()}%',
              onChanged: (v) => update(s.copyWith(gain: v)),
              onChangeEnd: (_) => controller.previewRole(role),
            ),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: () => update(controller.defaultFor(role)),
                child: const Text('Reset'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LabeledSlider extends StatelessWidget {
  const _LabeledSlider({
    super.key,
    required this.label,
    required this.value,
    required this.min,
    required this.max,
    required this.divisions,
    required this.text,
    required this.onChanged,
    required this.onChangeEnd,
  });

  final String label;
  final double value;
  final double min;
  final double max;
  final int divisions;
  final String text;
  final ValueChanged<double> onChanged;
  final ValueChanged<double> onChangeEnd;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        SizedBox(width: 64, child: Text(label)),
        Expanded(
          child: Slider(
            value: value.clamp(min, max),
            min: min,
            max: max,
            divisions: divisions,
            onChanged: onChanged,
            onChangeEnd: onChangeEnd,
          ),
        ),
        SizedBox(width: 72, child: Text(text, textAlign: TextAlign.end)),
      ],
    );
  }
}
