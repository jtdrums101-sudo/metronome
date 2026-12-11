import 'package:flutter/material.dart';

import '../engine/models.dart' show CueWord;
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../state/meter.dart';
import 'groove_pages.dart';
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
    this.metronome,
  });

  /// When given, the section's drums can be chosen and edited here (a Click | Drums switch).
  final MetronomeController? metronome;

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

  /// The drum settings of one section: its groove, the fill, and a way into the groove editor.
  List<Widget> _drumsLines(BuildContext context, SongSection s) {
    final m = metronome!;
    final lib = m.grooves;
    final g = lib.byId(s.groove);
    final f = lib.byId(s.fill);
    final i = index;
    final t = Theme.of(context);
    return [
      _Line(
        label: 'Groove',
        value: g?.name ?? (s.groove == null ? 'None' : 'Missing'),
        fieldKey: Key('groove-$i'),
        onTap: () async {
          final r = await pickGroove(context, lib, fills: false, current: s.groove, noneLabel: 'None (no drums here)');
          if (r == null) return;
          final cur = read();
          write(r.value == null ? cur.copyWith(clearGroove: true, clearFill: true) : cur.copyWith(groove: r.value));
        },
      ),
      if (g != null) ...[
        _Line(
          label: 'Fill on the last bar',
          value: f?.name ?? 'None',
          fieldKey: Key('fill-$i'),
          onTap: () async {
            final r = await pickGroove(context, lib, fills: true, current: s.fill);
            if (r == null) return;
            final cur = read();
            write(r.value == null ? cur.copyWith(clearFill: true) : cur.copyWith(fill: r.value));
          },
        ),
        if (!g.fitsMeter(s.num))
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Row(children: [
              Expanded(
                child: Text(
                  'This groove is written for ${g.num}/${g.den}; the section is ${s.num}/${s.den}, so it is cut or repeated.',
                  key: Key('groove-mismatch-$i'),
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
              ),
              TextButton(
                key: Key('groove-use-meter-$i'),
                onPressed: () => write(read().withMeter(g.num, g.den)),
                child: Text('Use ${g.num}/${g.den}'),
              ),
            ]),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: Key('groove-edit-$i'),
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute<void>(builder: (_) => GrooveEditorPage(grooveId: g.id, metronome: m)),
            ),
            icon: const Icon(Icons.tune),
            label: const Text('Edit this groove'),
          ),
        ),
      ],
    ];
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
            _ClickDrumsTabs(
              index: i,
              hasDrums: metronome != null,
              clickChildren: [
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
              drumsChildren: () => _drumsLines(context, s),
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


/// Click | Drums: the settings of the click (subdivision, count-in, voice) or of the drums
/// (groove, fill) for one section. Tempo, bars and meter above are shared by both.
class _ClickDrumsTabs extends StatefulWidget {
  const _ClickDrumsTabs({
    required this.index,
    required this.hasDrums,
    required this.clickChildren,
    required this.drumsChildren,
  });

  final int index;
  final bool hasDrums;
  final List<Widget> clickChildren;
  final List<Widget> Function() drumsChildren;

  @override
  State<_ClickDrumsTabs> createState() => _ClickDrumsTabsState();
}

class _ClickDrumsTabsState extends State<_ClickDrumsTabs> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    if (!widget.hasDrums) return Column(children: widget.clickChildren);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: SegmentedButton<int>(
            key: Key('section-tabs-${widget.index}'),
            showSelectedIcon: false,
            segments: [
              ButtonSegment(value: 0, label: const Text('Click'), icon: const Icon(Icons.graphic_eq), tooltip: 'Click settings'),
              ButtonSegment(value: 1, label: const Text('Drums'), icon: const Icon(Icons.album_outlined), tooltip: 'Drum settings'),
            ],
            selected: {_tab},
            onSelectionChanged: (v) => setState(() => _tab = v.first),
          ),
        ),
        if (_tab == 0) ...widget.clickChildren else ...widget.drumsChildren(),
      ],
    );
  }
}
