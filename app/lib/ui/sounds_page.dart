import 'package:flutter/material.dart';

import '../engine/models.dart';
import '../state/decay_scale.dart';
import '../state/metronome_controller.dart';
import '../theme/app_theme.dart';
import 'settings_sheet.dart';
import 'voice_settings.dart';

/// The click's five sounds and the voice, as plain rows. Tap one for its settings.
class SoundsPage extends StatelessWidget {
  const SoundsPage({super.key, required this.controller});
  final MetronomeController controller;

  String _summary(RoleSettings s) {
    final name = controller.library.byEngineId(s.soundId)?.name ?? 'Sound ${s.soundId}';
    final parts = [name];
    if (s.semitones != 0) parts.add('${s.semitones > 0 ? '+' : ''}${s.semitones.round()} st');
    if (s.decayMs > 0) parts.add('decay ${s.decayMs.round()} ms');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                Text('Sounds', style: t.textTheme.headlineMedium),
                const SizedBox(height: 16),
                if (c.voiceAvailable || c.cuesAvailable) ...[
                  _SoundRow(
                    key: const Key('voice-row'),
                    leading: Icon(Icons.record_voice_over, color: cs.primary),
                    title: 'Voice',
                    subtitle: voiceSummary(c) == 'Off'
                        ? 'Off'
                        : 'On: ${voiceSummary(c).toLowerCase()}',
                    onTap: () => showSettingsSheet(
                      context,
                      title: 'Voice',
                      listenable: c,
                      body: (_) => VoiceSettings(controller: c),
                    ),
                  ),
                  const SizedBox(height: 22),
                ],
                Text('Click sounds',
                    style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 8),
                for (final r in SoundRole.values) ...[
                  _SoundRow(
                    key: Key('row-${r.name}'),
                    title: r.label,
                    subtitle: _summary(c.role(r)),
                    trailing: IconButton.filledTonal(
                      key: Key('preview-${r.name}'),
                      tooltip: 'Preview ${r.label}',
                      color: Palette.redTint,
                      onPressed: () => c.previewRole(r),
                      icon: const Icon(Icons.volume_up),
                    ),
                    onTap: () => _openRole(context, r),
                  ),
                  const SizedBox(height: 10),
                ],
              ],
            ),
          ),
        );
      },
    );
  }

  void _openRole(BuildContext context, SoundRole role) {
    final c = controller;
    showSettingsSheet(
      context,
      title: role.label,
      listenable: c,
      trailing: IconButton.filledTonal(
        key: const Key('sheet-preview'),
        tooltip: 'Preview ${role.label}',
        color: Palette.redTint,
        onPressed: () => c.previewRole(role),
        icon: const Icon(Icons.volume_up),
      ),
      body: (ctx) => _RoleSettings(controller: c, role: role),
    );
  }
}

class _SoundRow extends StatelessWidget {
  const _SoundRow({
    super.key,
    required this.title,
    required this.subtitle,
    required this.onTap,
    this.leading,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final VoidCallback onTap;
  final Widget? leading;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Card(
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 68),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 10, 8),
            child: Row(
              children: [
                if (leading != null) ...[leading!, const SizedBox(width: 14)],
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(title, style: t.textTheme.titleMedium),
                      Text(subtitle,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                    ],
                  ),
                ),
                ?trailing,
                if (trailing == null) Icon(Icons.chevron_right, color: cs.outline),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Sound choice, pitch, decay and volume for one part of the click.
class _RoleSettings extends StatelessWidget {
  const _RoleSettings({required this.controller, required this.role});
  final MetronomeController controller;
  final SoundRole role;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final s = controller.role(role);
    final sounds = controller.library.entries;
    void update(RoleSettings n) => controller.updateRole(role, n);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(role.hint, style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        const SizedBox(height: 12),
        DropdownMenu<int>(
          key: ValueKey('sound-${role.name}-${s.soundId}'),
          initialSelection: s.soundId,
          expandedInsets: EdgeInsets.zero,
          label: const Text('Sound'),
          dropdownMenuEntries: [
            for (final e in sounds) DropdownMenuEntry(value: e.engineId, label: e.name),
          ],
          onSelected: (v) {
            if (v == null) return;
            update(s.copyWith(soundId: v));
            controller.previewRole(role);
          },
        ),
        const SizedBox(height: 4),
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
            key: const Key('reset-role'),
            onPressed: () => update(controller.defaultFor(role)),
            child: const Text('Reset'),
          ),
        ),
      ],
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
