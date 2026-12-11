import 'dart:async';

import 'package:flutter/material.dart';

import '../engine/models.dart';
import '../platform/screen_awake.dart';
import '../songs/song.dart';
import '../songs/tap_along.dart';
import '../state/meter.dart';
import '../state/songs_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import 'hold_repeat_button.dart';
import 'keyboard.dart';
import 'number_dialog.dart';
import 'section_strip.dart';
import 'select_all_on_focus.dart';

enum _Step { tempo, listen, result }

/// Make a song by listening to one: give its tempo (type it, step it, or tap it), then tap
/// each section's name the moment it starts. The page pops with the new [Song].
class TapAlongPage extends StatefulWidget {
  const TapAlongPage({super.key, required this.songs, this.clock});
  final SongsController songs;

  /// The time source (tests use a fake one).
  final Duration Function()? clock;

  @override
  State<TapAlongPage> createState() => _TapAlongPageState();
}

class _TapAlongPageState extends State<TapAlongPage> {
  final Stopwatch _stopwatch = Stopwatch()..start();
  late final Duration Function() _now =
      widget.clock ?? () => _stopwatch.elapsed;

  _Step _step = _Step.tempo;
  double _bpm = 120;
  bool _typedTempo =
      true; // typed or stepped: trusted; tapped: may be a little off
  (int, int) _meter = (4, 4);
  bool _tapPad = false;
  final TapTempo _tapTempo = TapTempo();
  int _tapCount = 0;

  Duration? _t0;
  Duration _elapsed = Duration.zero;
  final List<TapMark> _marks = [];
  Timer? _ticker;

  TapAlongResult? _result;
  bool _fit = false;
  final Map<int, int> _barsOverride = {};
  final TextEditingController _name = TextEditingController(text: 'New song');

  @override
  void dispose() {
    _ticker?.cancel();
    _name.dispose();
    keepScreenOn(false);
    super.dispose();
  }

  String _bpmText(double b) =>
      b % 1 == 0 ? b.toStringAsFixed(0) : b.toStringAsFixed(1);

  int get _beatsPerBar => _meter.$1;

  // ---- tempo step

  void _setBpm(double b, {required bool typed}) => setState(() {
    _bpm = b.clamp(minSongBpm, maxSongBpm).toDouble();
    _typedTempo = typed;
  });

  Future<void> _typeBpm() async {
    final v = await showNumberDialog(
      context,
      title: 'Tempo',
      initial: _bpm.round(),
      min: minSongBpm.round(),
      max: maxSongBpm.round(),
      suffix: 'BPM',
    );
    if (v != null) _setBpm(v.toDouble(), typed: true);
  }

  void _tapBeat() {
    final b = _tapTempo.tap(_now());
    setState(() {
      _tapCount = _tapTempo.count;
      if (b != null) {
        _bpm = b;
        _typedTempo = false;
      }
    });
  }

  // ---- listening

  void _startListening() {
    setState(() {
      _step = _Step.listen;
      _marks.clear();
      _t0 = null;
      _elapsed = Duration.zero;
    });
    keepScreenOn(true);
  }

  void _mark(CueWord type) {
    if (_t0 == null) {
      _t0 = _now();
      _ticker = Timer.periodic(const Duration(milliseconds: 100), (_) {
        if (mounted && _t0 != null) setState(() => _elapsed = _now() - _t0!);
      });
    }
    setState(() {
      _elapsed = _now() - _t0!;
      _marks.add(TapMark(type, _elapsed));
    });
  }

  void _undo() {
    if (_marks.isEmpty) return;
    setState(() {
      _marks.removeLast();
      if (_marks.isEmpty) {
        _ticker?.cancel();
        _ticker = null;
        _t0 = null;
        _elapsed = Duration.zero;
      }
    });
  }

  void _restart() {
    _ticker?.cancel();
    _ticker = null;
    setState(() {
      _marks.clear();
      _t0 = null;
      _elapsed = Duration.zero;
      _result = null;
      _barsOverride.clear();
      _step = _Step.tempo;
      _tapPad = false;
    });
    keepScreenOn(false);
  }

  void _done() {
    if (_marks.isEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          const SnackBar(content: Text('Tap at least one section first.')),
        );
      return;
    }
    _ticker?.cancel();
    _ticker = null;
    final end = _now() - _t0!;
    _fit = !_typedTempo; // a typed tempo is kept; a tapped one is fitted
    _barsOverride.clear();
    setState(() {
      _elapsed = end;
      _result = _compute(end);
      _step = _Step.result;
    });
    keepScreenOn(false);
  }

  TapAlongResult _compute(Duration end) => tapAlongResult(
    marks: _marks,
    end: end,
    bpm: _bpm,
    beatsPerBar: _beatsPerBar,
    fit: _fit,
  );

  int _barsOf(int i) => _barsOverride[i] ?? _result!.sections[i].bars;

  List<SongSection> _songSections(TapAlongResult r, {double? bpm}) => [
    for (var i = 0; i < r.sections.length; i++)
      SongSection(
        name: r.sections[i].type.label,
        bars: _result == null ? r.sections[i].bars : _barsOf(i),
        bpmStart: bpm ?? r.bpm,
        num: _meter.$1,
        den: _meter.$2,
        cue: r.sections[i].type,
      ),
  ];

  void _create() {
    final r = _result!;
    final name = _name.text.trim().isEmpty ? 'New song' : _name.text.trim();
    final song = Song(
      id: widget.songs.newId(),
      name: name,
      sections: _songSections(r),
    );
    widget.songs.importSong(song);
    Navigator.of(context).pop(song);
  }

  // ---- screens

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final body = switch (_step) {
      _Step.tempo => _tempoStep(t),
      _Step.listen => _listenStep(t),
      _Step.result => _resultStep(t),
    };
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Tap along')),
      body: centeredColumn(
        640,
        const EdgeInsets.fromLTRB(20, 8, 20, 24),
        (padding) => ListView(padding: padding, children: body),
      ),
    );
  }

  List<Widget> _tempoStep(ThemeData t) {
    final cs = t.colorScheme;
    return [
      Text('Tempo of the song', style: t.textTheme.titleLarge),
      const SizedBox(height: 4),
      Text(
        'Type it if you know it. Otherwise tap along with the beat.',
        style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
      ),
      const SizedBox(height: 20),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          HoldRepeatButton(
            icon: Icons.remove,
            label: 'Slower',
            size: 52,
            onStep: () => _setBpm((_bpm.roundToDouble()) - 1, typed: true),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: InkWell(
              key: const Key('tap-bpm'),
              borderRadius: BorderRadius.circular(12),
              onTap: _typeBpm,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Column(
                    children: [
                      Text(
                        _bpmText(_bpm),
                        key: const Key('tap-bpm-value'),
                        softWrap: false,
                        style: t.textTheme.displayLarge?.copyWith(
                          fontSize: 64,
                          fontWeight: FontWeight.w500,
                          height: 1.05,
                        ),
                      ),
                      Text(
                        'BPM · tap to type',
                        style: t.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
          HoldRepeatButton(
            icon: Icons.add,
            label: 'Faster',
            size: 52,
            onStep: () => _setBpm((_bpm.roundToDouble()) + 1, typed: true),
          ),
        ],
      ),
      const SizedBox(height: 16),
      Center(
        child: OutlinedButton.icon(
          key: const Key('tap-toggle-pad'),
          onPressed: () => setState(() => _tapPad = !_tapPad),
          icon: const Icon(Icons.touch_app_outlined),
          label: Text(_tapPad ? 'Hide the tap pad' : 'Tap it instead'),
        ),
      ),
      if (_tapPad) ...[
        const SizedBox(height: 12),
        Center(
          child: SizedBox(
            width: 120,
            height: 120,
            child: FilledButton(
              key: const Key('tap-pad'),
              style: FilledButton.styleFrom(shape: const CircleBorder()),
              onPressed: _tapBeat,
              child: const Text('Tap', style: TextStyle(fontSize: 20)),
            ),
          ),
        ),
        const SizedBox(height: 8),
        Center(
          child: Text(
            _tapCount >= 4
                ? 'Keep tapping to refine it'
                : 'Tap the beat: ${4 - _tapCount} more',
            key: const Key('tap-pad-hint'),
            style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
          ),
        ),
      ],
      const SizedBox(height: 24),
      Text('Time signature', style: t.textTheme.titleMedium),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          for (final (n, d) in meterPresets)
            ChoiceChip(
              key: Key('tap-meter-$n-$d'),
              label: Text('$n/$d'),
              selected: _meter == (n, d),
              onSelected: (_) => setState(() => _meter = (n, d)),
            ),
        ],
      ),
      const SizedBox(height: 28),
      FilledButton.icon(
        key: const Key('tap-next'),
        onPressed: _startListening,
        icon: const Icon(Icons.arrow_forward),
        label: const Text('Next'),
      ),
    ];
  }

  List<Widget> _listenStep(ThemeData t) {
    final cs = t.colorScheme;
    final live = tapAlongResult(
      marks: _marks,
      end: _elapsed,
      bpm: _bpm,
      beatsPerBar: _beatsPerBar,
    );
    final song = Song(id: 'live', sections: _songSections(live));
    final current = _marks.isEmpty ? null : _marks.last.type;
    return [
      Center(
        child: Text(
          formatDuration(_elapsed),
          key: const Key('tap-clock'),
          style: t.textTheme.displayMedium?.copyWith(
            fontFeatures: const [FontFeature.tabularFigures()],
          ),
        ),
      ),
      const SizedBox(height: 8),
      if (_marks.isNotEmpty)
        SectionStrip(song: song, height: 16)
      else
        const SizedBox(height: 16),
      const SizedBox(height: 8),
      Center(
        child: Text(
          current == null
              ? 'Start the song, then tap each section the moment it starts.'
              : 'Now: ${current.label} · ${_marks.length} ${_marks.length == 1 ? 'section' : 'sections'} so far',
          key: const Key('tap-status'),
          textAlign: TextAlign.center,
          style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
        ),
      ),
      const SizedBox(height: 16),
      LayoutBuilder(
        builder: (context, box) {
          const gap = 8.0;
          final w = (box.maxWidth - 2 * gap) / 3;
          return Wrap(
            spacing: gap,
            runSpacing: gap,
            children: [
              for (final c in CueWord.values)
                SizedBox(
                  width: w,
                  height: 56,
                  child: (current == c ? FilledButton.new : FilledButton.tonal)(
                    key: Key('tap-${c.name}'),
                    style: FilledButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                    ),
                    onPressed: () => _mark(c),
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Text(c.label),
                    ),
                  ),
                ),
            ],
          );
        },
      ),
      const SizedBox(height: 20),
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Wrap(
              children: [
                TextButton.icon(
                  key: const Key('tap-undo'),
                  onPressed: _marks.isEmpty ? null : _undo,
                  icon: const Icon(Icons.undo),
                  label: const Text('Undo'),
                ),
                TextButton(
                  key: const Key('tap-restart'),
                  onPressed: _restart,
                  child: const Text('Start over'),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          FilledButton.icon(
            key: const Key('tap-done'),
            onPressed: _done,
            icon: const Icon(Icons.check),
            label: const Text('Done'),
          ),
        ],
      ),
      const SizedBox(height: 8),
      Text(
        'Tap Done when the last section ends.',
        style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
      ),
    ];
  }

  List<Widget> _resultStep(ThemeData t) {
    final cs = t.colorScheme;
    final r = _result!;
    final sections = _songSections(r);
    final song = Song(id: 'result', name: _name.text, sections: sections);
    final colors = sectionColorIndexes(sections);
    return [
      SelectAllOnFocus(child: TextField(
        key: const Key('tap-name'),
        controller: _name,
        onTapOutside: closeKeyboard,
        textInputAction: TextInputAction.done,
        onSubmitted: closeKeyboard,
        decoration: const InputDecoration(labelText: 'Song name'),
      )),
      const SizedBox(height: 16),
      SectionStrip(song: song, height: 16),
      const SizedBox(height: 8),
      Text(
        '${sections.length} ${sections.length == 1 ? 'section' : 'sections'} · ${song.totalBars} bars · ${_bpmText(r.bpm)} BPM · ${_meter.$1}/${_meter.$2}',
        key: const Key('tap-result-summary'),
        style: t.textTheme.titleSmall,
      ),
      const SizedBox(height: 8),
      SwitchListTile(
        key: const Key('tap-fit'),
        contentPadding: EdgeInsets.zero,
        title: const Text('Fit the tempo to whole bars'),
        subtitle: Text(
          _fit
              ? (_typedTempo
                    ? 'The tempo was nudged from ${_bpmText(_bpm)} to ${_bpmText(r.bpm)} BPM so the sections come out in whole bars.'
                    : 'Your tapped tempo was nudged to ${_bpmText(r.bpm)} BPM so the sections come out in whole bars.')
              : (_typedTempo
                    ? 'Off: you typed ${_bpmText(_bpm)} BPM, so it is used as it is.'
                    : 'Off: the tapped tempo is used as it is.'),
          key: const Key('tap-fit-note'),
        ),
        value: _fit,
        onChanged: (v) => setState(() {
          _fit = v;
          _barsOverride.clear();
          _result = _compute(_elapsed);
        }),
      ),
      const SizedBox(height: 8),
      for (var i = 0; i < r.sections.length; i++)
        Padding(
          padding: const EdgeInsets.only(bottom: 6),
          child: Card(
            key: Key('tap-row-$i'),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 4),
              child: Row(
                children: [
                  Container(
                    width: 12,
                    height: 12,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: Palette.section(colors[i]),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          r.sections[i].type.label,
                          style: t.textTheme.titleSmall,
                        ),
                        Text(
                          'heard ${formatDuration(r.sections[i].heard)}',
                          style: t.textTheme.bodySmall?.copyWith(
                            color: cs.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    key: Key('tap-bars-minus-$i'),
                    tooltip: 'One bar less',
                    onPressed: _barsOf(i) > 1
                        ? () =>
                              setState(() => _barsOverride[i] = _barsOf(i) - 1)
                        : null,
                    icon: const Icon(Icons.remove),
                  ),
                  SizedBox(
                    width: 64,
                    child: Text(
                      '${_barsOf(i)} bars',
                      key: Key('tap-bars-$i'),
                      textAlign: TextAlign.center,
                      style: t.textTheme.titleSmall,
                    ),
                  ),
                  IconButton(
                    key: Key('tap-bars-plus-$i'),
                    tooltip: 'One bar more',
                    onPressed: _barsOf(i) < maxBars
                        ? () =>
                              setState(() => _barsOverride[i] = _barsOf(i) + 1)
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
            ),
          ),
        ),
      const SizedBox(height: 16),
      FilledButton.icon(
        key: const Key('tap-create'),
        onPressed: _create,
        icon: const Icon(Icons.check),
        label: const Text('Create song'),
      ),
      const SizedBox(height: 8),
      OutlinedButton(
        key: const Key('tap-again'),
        onPressed: _restart,
        child: const Text('Start again'),
      ),
    ];
  }
}
