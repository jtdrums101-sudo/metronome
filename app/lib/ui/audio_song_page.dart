import 'dart:async';
import 'dart:math' as math;

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';

import '../analysis/beat_analysis.dart';
import '../analysis/tempo_plan.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import '../theme/app_theme.dart';
import 'select_all_on_focus.dart';
import 'settings_sheet.dart';
import 'tempo_curve.dart';

/// Opens the system file picker for an audio file; null when cancelled.
typedef AudioPicker = Future<String?> Function();

Future<String?> pickAudioFile() async {
  final files = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: const ['wav', 'flac', 'mp3']);
  return files.isEmpty ? null : files.first.path;
}

/// Make a song from a recording: the app finds the beats, follows the tempo (including a speed-up
/// or slow-down) and proposes sections. Pops with the new [Song].
class AudioSongPage extends StatefulWidget {
  const AudioSongPage({
    super.key,
    required this.songs,
    required this.metronome,
    required this.analyzer,
    this.pick = pickAudioFile,
  });

  final SongsController songs;
  final MetronomeController metronome;
  final AudioAnalyzer analyzer;
  final AudioPicker pick;

  @override
  State<AudioSongPage> createState() => _AudioSongPageState();
}

class _AudioSongPageState extends State<AudioSongPage> {
  AnalysisMode _mode = AnalysisMode.click;
  String? _file; // the audio to analyse
  String? _soundFile; // click mode: the song itself, to find sections by sound
  bool _busy = false;
  String? _error;

  BeatAnalysis? _beats;
  AudioFeatures? _features;
  PlanOptions _options = const PlanOptions();

  /// How far the click may stray from the audio, per Detail level (Exact, Balanced, Simple).
  /// A click track is steady to a millisecond; a recording played by people is not.
  static const Map<AnalysisMode, List<double>> _detailMs = {
    AnalysisMode.click: [12, 40, 120],
    AnalysisMode.mix: [45, 120, 250],
  };

  /// The Detail level shown as selected: 0-2 follow the tempo more or less closely, 3 = Steady.
  int _detailLevel() {
    if (_options.steady) return 3;
    final levels = _detailMs[_mode]!;
    final v = _options.driftMs ?? levels[0];
    var best = 0;
    for (var i = 1; i < levels.length; i++) {
      if ((levels[i] - v).abs() < (levels[best] - v).abs()) best = i;
    }
    return best;
  }
  TempoPlan? _plan;
  final Map<int, String> _names = {};
  final TextEditingController _name = TextEditingController();

  static const _previewId = 'audio-preview';

  @override
  void initState() {
    super.initState();
    widget.metronome.addListener(_onMetronome);
  }

  @override
  void dispose() {
    final m = widget.metronome;
    m.removeListener(_onMetronome);
    // stopping tells every listener; the tree is locked while a page is being torn down
    if (_previewing) scheduleMicrotask(m.stop);
    _name.dispose();
    super.dispose();
  }

  void _onMetronome() {
    if (mounted) setState(() {});
  }

  bool get _previewing => widget.metronome.playing && widget.metronome.activeSong?.id == _previewId;

  String _baseName(String path) {
    final n = path.split(RegExp(r'[\\/]')).last;
    final dot = n.lastIndexOf('.');
    return dot > 0 ? n.substring(0, dot) : n;
  }

  Future<void> _choose({required bool sound}) async {
    final p = await widget.pick();
    if (p == null || !mounted) return;
    setState(() {
      if (sound) {
        _soundFile = p;
      } else {
        _file = p;
        _beats = null;
        _plan = null;
      }
      _error = null;
    });
  }

  Future<void> _analyse() async {
    final path = _file;
    if (path == null) return;
    if (_previewing) widget.metronome.stop();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final beats = await widget.analyzer.beats(path, _mode);
      AudioFeatures? feats;
      final src = _mode == AnalysisMode.mix ? path : _soundFile;
      if (src != null) feats = await widget.analyzer.features(src, beats.times);
      if (!mounted) return;
      _beats = beats;
      _features = feats;
      _options = PlanOptions(driftMs: _detailMs[_mode]![_mode == AnalysisMode.mix ? 1 : 0]);
      _names.clear();
      if (_name.text.isEmpty) _name.text = _baseName(path);
      _replan();
      if (_plan!.sections.isEmpty) {
        _error = "Found ${beats.times.length} beats, which isn't enough to make a song (it needs at least two bars). Try a longer recording.";
        _beats = null;
        _plan = null;
      }
    } on AnalysisException catch (e) {
      _error = e.message;
    } catch (_) {
      _error = "Couldn't analyse this file.";
    }
    if (mounted) setState(() => _busy = false);
  }

  void _replan() {
    final b = _beats;
    if (b == null) return;
    _plan = buildPlan(b, features: _features, options: _options, mode: _mode);
  }

  void _setOptions(PlanOptions o) {
    if (_previewing) widget.metronome.stop();
    setState(() {
      _options = o;
      _replan();
    });
  }

  Song _song(String id) {
    final p = _plan!;
    final song = p.toSong(id, _name.text.trim().isEmpty ? 'New song' : _name.text.trim());
    return song.copyWith(sections: [
      for (var i = 0; i < song.sections.length; i++)
        if (_names[i] case final n? when n.trim().isNotEmpty) _rename(song.sections[i], n.trim()) else song.sections[i],
    ]);
  }

  SongSection _rename(SongSection s, String name) => SongSection(
        name: name,
        bars: s.bars,
        bpmStart: s.bpmStart,
        bpmEnd: s.bpmEnd,
        num: s.num,
        den: s.den,
        countInBars: s.countInBars,
      );

  void _preview() {
    final m = widget.metronome;
    if (_previewing) {
      m.stop();
      return;
    }
    m.playSong(_song(_previewId));
  }

  void _create() {
    if (_previewing) widget.metronome.stop();
    final song = _song(widget.songs.newId());
    widget.songs.importSong(song);
    Navigator.of(context).pop(song);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Song from audio')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + sheetBottomInset(context)),
            children: [
              _source(context),
              if (_busy) ...[
                const SizedBox(height: 16),
                const LinearProgressIndicator(key: Key('audio-busy')),
                const SizedBox(height: 6),
                Text('Listening…', style: t.textTheme.bodyMedium?.copyWith(color: Palette.textMuted)),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Card(
                  key: const Key('audio-error'),
                  color: Palette.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(_error!, style: t.textTheme.bodyMedium?.copyWith(color: Palette.error)),
                  ),
                ),
              ],
              if (_plan != null && !_busy) ..._result(context, _plan!),
            ],
          ),
        ),
      ),
    );
  }

  Widget _source(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('What is in the file?', style: t.textTheme.titleMedium),
            const SizedBox(height: 8),
            SegmentedButton<AnalysisMode>(
              key: const Key('audio-mode'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: AnalysisMode.click, label: Text('Click track')),
                ButtonSegment(value: AnalysisMode.mix, label: Text('Full mix')),
              ],
              selected: {_mode},
              onSelectionChanged: _busy
                  ? null
                  : (s) => setState(() {
                        _mode = s.first;
                        _beats = null;
                        _plan = null;
                        _error = null;
                      }),
            ),
            const SizedBox(height: 8),
            Text(
              _mode == AnalysisMode.click
                  ? 'The click on its own, for example a rendered click track. This is the most exact: '
                      'every tick is found, so a tempo that speeds up is followed to the millisecond.'
                  : 'The whole song. The beat is followed through the music, including a tempo that '
                      'speeds up or slows down. Expect to check the result: busy or unsteady music can fool it.',
              style: t.textTheme.bodySmall?.copyWith(color: Palette.textMuted),
            ),
            const SizedBox(height: 12),
            Text(_file == null ? 'No file chosen' : _file!.split(RegExp(r'[\\/]')).last,
                key: const Key('audio-file'), maxLines: 1, overflow: TextOverflow.ellipsis),
            const SizedBox(height: 4),
            OutlinedButton.icon(
              key: const Key('audio-choose'),
              onPressed: _busy ? null : () => _choose(sound: false),
              icon: const Icon(Icons.audio_file_outlined),
              label: Text(_file == null ? 'Choose file' : 'Change'),
            ),
            if (_mode == AnalysisMode.click) ...[
              const SizedBox(height: 8),
              Text(
                _soundFile == null ? 'Optional: the song itself, to find its sections' : _soundFile!.split(RegExp(r'[\\/]')).last,
                key: const Key('audio-sound-file'),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: t.textTheme.bodyMedium?.copyWith(color: Palette.textMuted),
              ),
              const SizedBox(height: 4),
              Wrap(spacing: 8, children: [
                OutlinedButton(
                  key: const Key('audio-choose-sound'),
                  onPressed: _busy ? null : () => _choose(sound: true),
                  child: Text(_soundFile == null ? 'Add' : 'Change'),
                ),
                if (_soundFile != null)
                  TextButton(
                    key: const Key('audio-remove-sound'),
                    onPressed: _busy ? null : () => setState(() => _soundFile = null),
                    child: const Text('Remove'),
                  ),
              ]),
            ],
            const SizedBox(height: 12),
            Text('WAV, FLAC or MP3.', style: t.textTheme.bodySmall?.copyWith(color: Palette.textMuted)),
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: FilledButton(
                key: const Key('audio-analyse'),
                onPressed: _busy || _file == null ? null : _analyse,
                child: Text(_plan == null ? 'Analyse' : 'Analyse again'),
              ),
            ),
          ],
        ),
      ),
    );
  }

  String _confidenceWord(double c) => c >= 0.75 ? 'confident' : (c >= 0.45 ? 'fairly sure' : 'unsure, check it');

  List<Widget> _result(BuildContext context, TempoPlan p) {
    final t = Theme.of(context);
    final notes = <String>[
      if (_mode == AnalysisMode.click && !p.accentsFound) 'No louder first tick was found, so bars of ${p.beatsPerBar} beats are a guess. Change it below if it is wrong.',
      if (_mode == AnalysisMode.mix) 'The bar length and where bars start are a guess from a full mix. Change them below if they are wrong.',
      if (p.maxDriftMs >= 25)
        'In the worst place the click is up to ${p.maxDriftMs.round()} ms off the audio. A tempo that changes inside a bar, or beats that are not even, cannot be written more exactly with whole bars.'
      else if (p.bars >= 2)
        'The click stays within ${math.max(1, p.maxDriftMs.round())} ms of the audio.',
      if (p.tempoChanges) 'The tempo changes through the song: ${p.minBpm.round()} to ${p.maxBpm.round()} BPM.',
    ];
    return [
      const SizedBox(height: 16),
      Text('Result', style: t.textTheme.titleLarge),
      const SizedBox(height: 4),
      Text(
        '${p.beatCount} beats · ${p.bars} bars · ${p.minBpm.round() == p.maxBpm.round() ? '${p.minBpm.round()}' : '${p.minBpm.round()}–${p.maxBpm.round()}'} BPM · ${_confidenceWord(p.confidence)}',
        key: const Key('audio-summary'),
        style: t.textTheme.bodyMedium?.copyWith(color: Palette.textMuted),
      ),
      const SizedBox(height: 10),
      TempoCurve(plan: p),
      for (final n in notes)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text(n, style: t.textTheme.bodySmall?.copyWith(color: Palette.sand)),
        ),
      const SizedBox(height: 12),
      _adjust(context, p),
      const SizedBox(height: 12),
      Text('Sections', style: t.textTheme.titleMedium),
      const SizedBox(height: 4),
      for (var i = 0; i < p.sections.length; i++) _sectionRow(context, p, i),
      const SizedBox(height: 16),
      SelectAllOnFocus(
        child: TextField(
          key: const Key('audio-name'),
          controller: _name,
          decoration: const InputDecoration(labelText: 'Song name'),
        ),
      ),
      const SizedBox(height: 16),
      Wrap(
        spacing: 12,
        runSpacing: 8,
        alignment: WrapAlignment.end,
        children: [
          OutlinedButton.icon(
            key: const Key('audio-preview'),
            onPressed: _preview,
            icon: Icon(_previewing ? Icons.stop : Icons.play_arrow),
            label: Text(_previewing ? 'Stop' : 'Play the click'),
          ),
          FilledButton(key: const Key('audio-create'), onPressed: _create, child: const Text('Create song')),
        ],
      ),
    ];
  }

  Widget _sectionRow(BuildContext context, TempoPlan p, int i) {
    final t = Theme.of(context);
    final s = p.sections[i];
    final tempo = s.ramps ? '${s.bpmStart.toStringAsFixed(0)} → ${s.bpmEnd.toStringAsFixed(0)} BPM' : '${s.bpmStart.toStringAsFixed(0)} BPM';
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(children: [
        Expanded(
          child: SelectAllOnFocus(
            child: TextFormField(
              key: ValueKey('audio-section-$i-${p.sections.length}'),
              initialValue: _names[i] ?? s.name,
              decoration: const InputDecoration(isDense: true),
              onChanged: (v) => _names[i] = v,
            ),
          ),
        ),
        const SizedBox(width: 12),
        SizedBox(
          width: 150,
          child: Text('${s.bars} bars · $tempo',
              key: Key('audio-section-info-$i'), textAlign: TextAlign.right, style: t.textTheme.bodyMedium?.copyWith(color: Palette.textMuted)),
        ),
      ]),
    );
  }

  Widget _adjust(BuildContext context, TempoPlan p) {
    final t = Theme.of(context);
    Widget row(String label, Widget control) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 4),
          child: Row(children: [
            Expanded(child: Text(label, style: t.textTheme.bodyLarge)),
            Flexible(flex: 2, child: Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, child: control))),
          ]),
        );
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('Adjust', style: t.textTheme.titleMedium),
          row(
            'Beats in a bar',
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                key: const Key('audio-bar-minus'),
                tooltip: 'Fewer beats in a bar',
                icon: const Icon(Icons.remove),
                onPressed: p.beatsPerBar > 2 ? () => _setOptions(_options.copyWith(beatsPerBar: p.beatsPerBar - 1)) : null,
              ),
              Text('${p.beatsPerBar}', key: const Key('audio-bar-value'), style: t.textTheme.titleLarge),
              IconButton(
                key: const Key('audio-bar-plus'),
                tooltip: 'More beats in a bar',
                icon: const Icon(Icons.add),
                onPressed: p.beatsPerBar < 12 ? () => _setOptions(_options.copyWith(beatsPerBar: p.beatsPerBar + 1)) : null,
              ),
            ]),
          ),
          row(
            'Bar starts on beat',
            Row(mainAxisSize: MainAxisSize.min, children: [
              IconButton(
                key: const Key('audio-shift-minus'),
                tooltip: 'Start the bar one beat earlier',
                icon: const Icon(Icons.chevron_left),
                onPressed: () => _setOptions(_options.copyWith(downbeatShift: _options.downbeatShift - 1)),
              ),
              Text('${p.leadInBeats + 1}', key: const Key('audio-shift-value'), style: t.textTheme.titleLarge),
              IconButton(
                key: const Key('audio-shift-plus'),
                tooltip: 'Start the bar one beat later',
                icon: const Icon(Icons.chevron_right),
                onPressed: () => _setOptions(_options.copyWith(downbeatShift: _options.downbeatShift + 1)),
              ),
            ]),
          ),
          if (_mode == AnalysisMode.click)
            row(
              'Ticks per beat',
              SegmentedButton<int>(
                key: const Key('audio-ticks'),
                showSelectedIcon: false,
                segments: const [
                  ButtonSegment(value: 1, label: Text('1')),
                  ButtonSegment(value: 2, label: Text('2')),
                  ButtonSegment(value: 4, label: Text('4')),
                ],
                selected: {_options.ticksPerBeat},
                onSelectionChanged: (s) => _setOptions(_options.copyWith(ticksPerBeat: s.first)),
              ),
            ),
          row(
            'Detail',
            SegmentedButton<int>(
              key: const Key('audio-detail'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0, label: Text('Exact')),
                ButtonSegment(value: 1, label: Text('Balanced')),
                ButtonSegment(value: 2, label: Text('Simple')),
                ButtonSegment(value: 3, label: Text('Steady')),
              ],
              selected: {_detailLevel()},
              onSelectionChanged: (s) => _setOptions(s.first == 3
                  ? _options.copyWith(steady: true)
                  : _options.copyWith(steady: false, driftMs: _detailMs[_mode]![s.first])),
            ),
          ),
          row(
            'Tempo',
            SegmentedButton<double>(
              key: const Key('audio-scale'),
              showSelectedIcon: false,
              segments: const [
                ButtonSegment(value: 0.5, label: Text('Halve')),
                ButtonSegment(value: 1.0, label: Text('As found')),
                ButtonSegment(value: 2.0, label: Text('Double')),
              ],
              selected: {_options.tempoScale},
              onSelectionChanged: (s) => _setOptions(_options.copyWith(tempoScale: s.first)),
            ),
          ),
        ]),
      ),
    );
  }
}
