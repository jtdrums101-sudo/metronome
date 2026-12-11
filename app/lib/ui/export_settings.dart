import 'package:flutter/material.dart';

import '../engine/models.dart' show AudioFileFormat;
import '../export/export_options.dart';

/// The export choices shared by the single-song and the several-songs pages: file type and
/// bit depth, sample rate, stereo or mono, and what to include.
class ExportSettings extends StatelessWidget {
  const ExportSettings({
    super.key,
    required this.options,
    required this.onChanged,
    required this.voiceAvailable,
    required this.cuesAvailable,
    required this.anySongHasCues,
    this.anySongHasDrums = false,
    required this.cuesSubtitle,
  });

  final ExportOptions options;
  final ValueChanged<ExportOptions> onChanged;

  /// Whether the counting voice / the section announcements exist on this device.
  final bool voiceAvailable;
  final bool cuesAvailable;

  /// Whether any song being exported has a voice cue (else the announcements switch is off).
  final bool anySongHasCues;

  /// Whether any song being exported has drum grooves (else the drums switch is off).
  final bool anySongHasDrums;
  final String cuesSubtitle;

  /// WAV / FLAC / MIDI: the file family. The bit depth is chosen separately.
  static String familyOf(ExportFormat f) => switch (f.audioFormat) {
        AudioFileFormat.wav => 'WAV',
        AudioFileFormat.flac => 'FLAC',
        null => 'MIDI',
      };

  static String _bitsLabel(ExportFormat f) => f.bits == 32 ? '32-bit float' : '${f.bits}-bit';

  void _pickFamily(String family) {
    final inFamily = [for (final f in ExportFormat.values) if (familyOf(f) == family) f];
    // keep the same bit depth when the new family offers it
    final same = inFamily.where((f) => f.bits == options.format.bits);
    onChanged(options.copyWith(format: same.isNotEmpty ? same.first : inFamily.first));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final o = options;
    final isAudio = o.format.isAudio;
    final family = familyOf(o.format);
    final bitChoices = [for (final f in ExportFormat.values) if (familyOf(f) == family && f.isAudio) f];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: double.infinity,
          child: SegmentedButton<String>(
            key: const Key('format-family'),
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 'WAV', label: Text('WAV')),
              ButtonSegment(value: 'FLAC', label: Text('FLAC')),
              ButtonSegment(value: 'MIDI', label: Text('MIDI')),
            ],
            selected: {family},
            onSelectionChanged: (s) => _pickFamily(s.first),
          ),
        ),
        if (isAudio) ...[
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final f in bitChoices)
                ChoiceChip(
                  key: Key('format-${f.name}'),
                  label: Text(_bitsLabel(f)),
                  selected: f == o.format,
                  onSelected: (_) => onChanged(o.copyWith(format: f)),
                ),
            ],
          ),
        ],
        const SizedBox(height: 8),
        Text(o.format.description,
            key: const Key('format-hint'),
            style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
        if (isAudio) ...[
          const SizedBox(height: 20),
          Wrap(
            spacing: 16,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              SegmentedButton<int>(
                key: const Key('rate'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 44100, label: Text('44.1 kHz')),
                  ButtonSegment(value: 48000, label: Text('48 kHz')),
                ],
                selected: {o.sampleRate},
                onSelectionChanged: (s) => onChanged(o.copyWith(sampleRate: s.first)),
              ),
              SegmentedButton<bool>(
                key: const Key('channels'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: false, label: Text('Stereo')),
                  ButtonSegment(value: true, label: Text('Mono')),
                ],
                selected: {o.mono},
                onSelectionChanged: (s) => onChanged(o.copyWith(mono: s.first)),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Text('Include', style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
          SwitchListTile(
            key: const Key('inc-click'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Click'),
            value: o.includeClick,
            onChanged: (v) => onChanged(o.copyWith(includeClick: v)),
          ),
          SwitchListTile(
            key: const Key('inc-drums'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Drums'),
            subtitle: Text(anySongHasDrums
                ? 'The drum grooves, mixed in with the click'
                : 'No drum grooves in this song yet'),
            value: o.includeDrums && anySongHasDrums,
            onChanged: anySongHasDrums ? (v) => onChanged(o.copyWith(includeDrums: v)) : null,
          ),
          if (voiceAvailable)
            SwitchListTile(
              key: const Key('inc-voice'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Voice count'),
              subtitle: const Text('"one, two, three, four…"'),
              value: o.includeVoice,
              onChanged: (v) => onChanged(o.copyWith(includeVoice: v)),
            ),
          if (cuesAvailable)
            SwitchListTile(
              key: const Key('inc-cues'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Section announcements'),
              subtitle: Text(cuesSubtitle),
              value: o.includeCues && anySongHasCues,
              onChanged: anySongHasCues ? (v) => onChanged(o.copyWith(includeCues: v)) : null,
            ),
          if (!o.hasSound)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('Switch on at least one of these to export audio.',
                  style: t.textTheme.bodySmall?.copyWith(color: cs.error)),
            ),
        ] else ...[
          const SizedBox(height: 12),
          Text(
            'A MIDI file holds notes, not sound: your DAW needs an instrument on the '
            'track to play them (a drum sampler, or a General MIDI synth). The click '
            'notes are on MIDI channel 10: 76 accent, 77 beat, 75 subdivision, 56 count-in. '
            'Each section becomes a marker, and gradual tempo changes are written into '
            'the tempo map. For a ready-made sound, export WAV or FLAC instead.',
            key: const Key('midi-note'),
            style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
