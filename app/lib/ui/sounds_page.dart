import 'package:flutter/material.dart';

import '../engine/models.dart';
import '../state/decay_scale.dart';
import '../state/metronome_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import '../update/updater.dart';
import 'settings_sheet.dart';
import 'credits_page.dart';
import 'update_tile.dart';
import 'voice_settings.dart';

/// The click's five sounds and the voice, as plain rows. Tap one for its settings: in a sheet
/// on a phone, in a pane beside the list on a wide window.
class SoundsPage extends StatefulWidget {
  const SoundsPage({super.key, required this.controller, this.updates});
  final MetronomeController controller;

  /// The app updater (Android and Windows); adds an "App" row at the foot of the list.
  final UpdateController? updates;

  @override
  State<SoundsPage> createState() => _SoundsPageState();
}

/// What the wide window's settings pane shows: the voice, or one of the click sounds.
const _voicePane = 'voice';

class _SoundsPageState extends State<SoundsPage> {
  MetronomeController get controller => widget.controller;
  String _selected = SoundRole.values.first.name;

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
    final wide = MediaQuery.sizeOf(context).width >= twoColumnBreakpoint;
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        final hasVoice = c.voiceAvailable || c.cuesAvailable;
        if (_selected == _voicePane && !hasVoice) _selected = SoundRole.values.first.name;
        List<Widget> rows() => [
              Text('Settings', style: t.textTheme.headlineMedium),
              const SizedBox(height: 16),
              if (hasVoice) ...[
                _SoundRow(
                  key: const Key('voice-row'),
                  selected: wide && _selected == _voicePane,
                  leading: Icon(Icons.record_voice_over, color: cs.primary),
                  title: 'Voice',
                  subtitle: voiceSummary(c) == 'Off' ? 'Off' : 'On: ${voiceSummary(c).toLowerCase()}',
                  onTap: () {
                    if (wide) {
                      setState(() => _selected = _voicePane);
                    } else {
                      showSettingsSheet(
                        context,
                        title: 'Voice',
                        listenable: c,
                        body: (_) => VoiceSettings(controller: c),
                      );
                    }
                  },
                ),
                const SizedBox(height: 22),
              ],
              Text('Click sounds', style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              for (final r in SoundRole.values) ...[
                _SoundRow(
                  key: Key('row-${r.name}'),
                  selected: wide && _selected == r.name,
                  title: r.label,
                  subtitle: _summary(c.role(r)),
                  trailing: IconButton.filledTonal(
                    key: Key('preview-${r.name}'),
                    tooltip: 'Preview ${r.label}',
                    color: Palette.redTint,
                    onPressed: () => c.previewRole(r),
                    icon: const Icon(Icons.volume_up),
                  ),
                  onTap: () {
                    if (wide) {
                      setState(() => _selected = r.name);
                    } else {
                      _openRole(context, r);
                    }
                  },
                ),
                const SizedBox(height: 10),
              ],
              const SizedBox(height: 14),
              Text('App', style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 8),
              if (widget.updates != null) UpdateTile(controller: widget.updates!),
              Card(
                child: ListTile(
                  key: const Key('credits-tile'),
                  leading: const Icon(Icons.info_outline),
                  title: const Text('Licences and credits'),
                  subtitle: const Text('Where the drum kit and the sounds come from'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(builder: (_) => const CreditsPage()),
                  ),
                ),
              ),
            ];
        if (!wide) {
          return centeredColumn(
            560,
            const EdgeInsets.all(16),
            (padding) => ListView(padding: padding, children: rows()),
          );
        }
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1400),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 5,
                  child: ListView(padding: const EdgeInsets.fromLTRB(24, 16, 12, 24), children: rows()),
                ),
                Expanded(
                  flex: 6,
                  child: ListView(
                    key: const Key('sounds-pane'),
                    padding: const EdgeInsets.fromLTRB(12, 16, 24, 24),
                    children: [_pane(context)],
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The settings of the selected row, beside the list.
  Widget _pane(BuildContext context) {
    final t = Theme.of(context);
    final c = controller;
    final isVoice = _selected == _voicePane;
    final role = SoundRole.values.firstWhere((r) => r.name == _selected, orElse: () => SoundRole.values.first);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(child: Text(isVoice ? 'Voice' : role.label, style: t.textTheme.titleLarge)),
                if (!isVoice)
                  IconButton.filledTonal(
                    key: const Key('pane-preview'),
                    tooltip: 'Preview ${role.label}',
                    color: Palette.redTint,
                    onPressed: () => c.previewRole(role),
                    icon: const Icon(Icons.volume_up),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (isVoice) VoiceSettings(controller: c) else _RoleSettings(controller: c, role: role),
          ],
        ),
      ),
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
    this.selected = false,
    this.leading,
    this.trailing,
  });

  /// Wide windows: this row's settings are showing in the pane beside the list.
  final bool selected;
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
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: selected ? Palette.redTint : cs.outlineVariant, width: selected ? 1.5 : 1),
      ),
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
