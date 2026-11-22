import 'package:flutter/material.dart';

import '../engine/models.dart' show CueWord;
import '../songs/song.dart';
import '../state/meter.dart';
import 'hold_repeat_button.dart';
import 'meter_picker.dart';
import 'number_dialog.dart';
import 'settings_sheet.dart';

String cueLabel(CueWord? c) => c?.label ?? 'Nothing';

/// Short description of a section's meter: "7/8" or "7/8 · 2 + 2 + 3".
String meterText(SongSection s) =>
    s.groups.isEmpty ? '${s.num}/${s.den}' : '${s.num}/${s.den} · ${groupingLabel(s.groups)}';

String countInText(SongSection s) => switch (s.countInBars) {
      0 => 'None',
      1 => '1 bar',
      final n => '$n bars',
    };

String subdivText(SongSection s) => s.subdiv == 1 ? 'Off' : '${s.subdiv} per beat';

/// One line per setting, with big controls: used in the phone sheet and, inline,
/// in the expanded section row on wide windows. It always shows the live section
/// (read through [read]), so nested sheets stay in step with the song.
class SectionForm extends StatelessWidget {
  const SectionForm({
    super.key,
    required this.index,
    required this.listenable,
    required this.read,
    required this.write,
  });

  final int index;
  final Listenable listenable;
  final SongSection Function() read;
  final ValueChanged<SongSection> write;

  Future<void> _typeNumber(BuildContext context,
      {required String title,
      required int initial,
      required int min,
      required int max,
      String? suffix,
      required ValueChanged<int> set}) async {
    final v = await showNumberDialog(context,
        title: title, initial: initial, min: min, max: max, suffix: suffix);
    if (v != null) set(v);
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: listenable,
      builder: (context, _) {
        final s = read();
        final i = index;
        void tempo(double bpm) => write(s.isRamp
            ? s.copyWith(bpmStart: bpm)
            : s.copyWith(bpmStart: bpm, bpmEnd: bpm));
        return Column(
          children: [
            _Line(
              label: 'Bars',
              child: _Stepper(
                value: '${s.bars}',
                minusKey: Key('bars-minus-$i'),
                plusKey: Key('bars-plus-$i'),
                what: 'bars',
                onMinus: () => write(s.copyWith(bars: s.bars - 1)),
                onPlus: () => write(s.copyWith(bars: s.bars + 1)),
                onTapValue: () => _typeNumber(context,
                    title: 'Number of bars',
                    initial: s.bars,
                    min: 1,
                    max: maxBars,
                    set: (v) => write(s.copyWith(bars: v))),
              ),
            ),
            _Line(
              label: s.isRamp ? 'Tempo at the start' : 'Tempo',
              child: _Stepper(
                value: '${s.bpmStart.round()}',
                minusKey: Key('bpm-minus-$i'),
                plusKey: Key('bpm-plus-$i'),
                what: 'tempo',
                onMinus: () => tempo(s.bpmStart - 1),
                onPlus: () => tempo(s.bpmStart + 1),
                onTapValue: () => _typeNumber(context,
                    title: 'Tempo',
                    initial: s.bpmStart.round(),
                    min: minSongBpm.round(),
                    max: maxSongBpm.round(),
                    suffix: 'BPM',
                    set: (v) => tempo(v.toDouble())),
              ),
            ),
            _Line(
              label: 'Gradual tempo change',
              child: Switch(
                key: Key('ramp-$i'),
                value: s.isRamp,
                onChanged: (on) => write(on
                    ? s.copyWith(
                        bpmEnd: s.bpmStart + 20 <= maxSongBpm ? s.bpmStart + 20 : s.bpmStart - 20)
                    : s.copyWith(bpmEnd: s.bpmStart)),
              ),
            ),
            if (s.isRamp)
              _Line(
                label: 'Ends at',
                child: _Stepper(
                  value: '${s.bpmEnd.round()}',
                  minusKey: Key('end-minus-$i'),
                  plusKey: Key('end-plus-$i'),
                  what: 'end tempo',
                  onMinus: () => write(s.copyWith(bpmEnd: s.bpmEnd - 1)),
                  onPlus: () => write(s.copyWith(bpmEnd: s.bpmEnd + 1)),
                  onTapValue: () => _typeNumber(context,
                      title: 'End tempo',
                      initial: s.bpmEnd.round(),
                      min: minSongBpm.round(),
                      max: maxSongBpm.round(),
                      suffix: 'BPM',
                      set: (v) => write(s.copyWith(bpmEnd: v.toDouble()))),
                ),
              ),
            _Line(
              label: 'Meter',
              value: meterText(s),
              fieldKey: Key('meter-$i'),
              onTap: () => showSettingsSheet(
                context,
                title: 'Time signature',
                listenable: listenable,
                body: (_) {
                  final c = read();
                  return MeterPicker(
                    num: c.num,
                    den: c.den,
                    groups: c.groups,
                    onSignature: (n, d) => write(c.withMeter(n, d)),
                    onGroups: (g) => write(c.copyWith(groups: g)),
                  );
                },
              ),
            ),
            _Line(
              label: 'Subdivision',
              value: subdivText(s),
              fieldKey: Key('subdiv-$i'),
              onTap: () async {
                final r = await showChoiceSheet<int>(
                  context,
                  title: 'Subdivision',
                  hint: 'Quiet ticks between the beats: 2 = eighths, 3 = triplets, 4 = sixteenths.',
                  current: s.subdiv,
                  options: const [(1, 'Off'), (2, '2 per beat'), (3, '3 per beat'), (4, '4 per beat'), (6, '6 per beat')],
                );
                if (r != null) write(read().copyWith(subdiv: r.value));
              },
            ),
            _Line(
              label: 'Count-in',
              value: countInText(s),
              fieldKey: Key('countin-$i'),
              onTap: () async {
                final r = await showChoiceSheet<int>(
                  context,
                  title: 'Count-in before this section',
                  current: s.countInBars,
                  options: const [(0, 'None'), (1, '1 bar'), (2, '2 bars'), (4, '4 bars')],
                );
                if (r != null) write(read().copyWith(countInBars: r.value));
              },
            ),
            _Line(
              label: 'Voice announces',
              value: cueLabel(s.cue),
              fieldKey: Key('cue-$i'),
              last: true,
              onTap: () async {
                final r = await showChoiceSheet<CueWord?>(
                  context,
                  title: 'Voice announces this section',
                  hint: 'Spoken during the last two beats before it starts.',
                  current: s.cue,
                  options: [(null, 'Nothing'), for (final w in CueWord.values) (w, w.label)],
                );
                if (r != null) {
                  final cur = read();
                  write(r.value == null ? cur.copyWith(clearCue: true) : cur.copyWith(cue: r.value));
                }
              },
            ),
          ],
        );
      },
    );
  }
}

/// A settings line: label on the left; a control on the right, or a value with a
/// chevron that opens a chooser.
class _Line extends StatelessWidget {
  const _Line({
    required this.label,
    this.child,
    this.value,
    this.onTap,
    this.fieldKey,
    this.last = false,
  });

  final String label;
  final Widget? child;
  final String? value;
  final VoidCallback? onTap;
  final Key? fieldKey;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final content = Container(
      constraints: const BoxConstraints(minHeight: 56),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          Expanded(child: Text(label, style: t.textTheme.bodyLarge)),
          ?child,
          if (value != null) ...[
            Flexible(
              child: Text(value!,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.end,
                  style: t.textTheme.bodyLarge),
            ),
            const SizedBox(width: 4),
            Icon(Icons.chevron_right, color: cs.outline),
          ],
        ],
      ),
    );
    if (onTap == null) return content;
    return InkWell(key: fieldKey, onTap: onTap, child: content);
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.value,
    required this.what,
    required this.onMinus,
    required this.onPlus,
    required this.onTapValue,
    this.minusKey,
    this.plusKey,
  });

  final String value;
  final String what;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final VoidCallback onTapValue;
  final Key? minusKey;
  final Key? plusKey;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        KeyedSubtree(
          key: minusKey,
          child: HoldRepeatButton(icon: Icons.remove, label: 'Less $what', size: 40, onStep: onMinus),
        ),
        InkWell(
          borderRadius: BorderRadius.circular(8),
          onTap: onTapValue,
          child: Container(
            constraints: const BoxConstraints(minWidth: 56),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            alignment: Alignment.center,
            child: Text(value, style: t.textTheme.titleLarge),
          ),
        ),
        KeyedSubtree(
          key: plusKey,
          child: HoldRepeatButton(icon: Icons.add, label: 'More $what', size: 40, onStep: onPlus),
        ),
      ],
    );
  }
}
