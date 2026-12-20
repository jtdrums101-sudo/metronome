import 'dart:async';

import 'package:flutter/material.dart';

import '../drums/groove.dart';
import '../drums/groove_library.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../theme/app_theme.dart';
import 'groove_grid.dart';
import 'select_all_on_focus.dart';
import 'settings_sheet.dart';

/// A short description for a groove row: "4/4 · Kick on 1 and 3 ..." or "Your own".
String grooveSubtitle(Groove g) {
  final meter = '${g.num}/${g.den}';
  if (!g.builtIn) return '$meter · your own';
  return g.note.isEmpty ? meter : '$meter · ${g.note}';
}

/// Lets the user choose a groove (or a fill when [fills]). Returns null if dismissed; otherwise
/// the chosen id, which is itself null for "None".
Future<({String? value})?> pickGroove(
  BuildContext context,
  GrooveLibrary library, {
  required bool fills,
  required String? current,
  String? noneLabel,
}) {
  return showModalBottomSheet<({String? value})>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    constraints: const BoxConstraints(maxWidth: 560),
    builder: (ctx) {
      final t = Theme.of(ctx);
      final list = fills ? library.fills : library.grooves;
      final mine = [for (final g in list) if (!g.builtIn) g];
      final builtIn = [for (final g in list) if (g.builtIn) g];
      Widget tile(Groove g) => ListTile(
            key: Key('groove-${g.id}'),
            title: Text(g.name),
            subtitle: Text(grooveSubtitle(g), maxLines: 2, overflow: TextOverflow.ellipsis),
            selected: g.id == current,
            selectedColor: Palette.redTint,
            trailing: g.id == current ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, (value: g.id)),
          );
      Widget header(String s) => Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: Text(s, style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
          );
      return ListView(
        shrinkWrap: true,
        padding: EdgeInsets.only(bottom: 16 + sheetBottomInset(ctx)),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
            child: Text(fills ? 'Fill on the last bar' : 'Drum groove', style: t.textTheme.titleLarge),
          ),
          ListTile(
            key: const Key('groove-none'),
            title: Text(noneLabel ?? 'None'),
            selected: current == null,
            selectedColor: Palette.redTint,
            trailing: current == null ? const Icon(Icons.check) : null,
            onTap: () => Navigator.pop(ctx, (value: null)),
          ),
          if (mine.isNotEmpty) ...[header('Your grooves'), for (final g in mine) tile(g)],
          header('Built in'),
          for (final g in builtIn) tile(g),
        ],
      );
    },
  );
}

/// Edit one groove: name, grid size and every step. Editing a built-in groove saves a copy of
/// your own; the original stays. "Play" loops it at the metronome's tempo.
class GrooveEditorPage extends StatefulWidget {
  const GrooveEditorPage({super.key, required this.grooveId, required this.metronome});
  final String grooveId;
  final MetronomeController metronome;

  @override
  State<GrooveEditorPage> createState() => _GrooveEditorPageState();
}

class _GrooveEditorPageState extends State<GrooveEditorPage> {
  late Groove _g;
  late final TextEditingController _name;
  bool _missing = false;
  String? _playingId;

  GrooveLibrary get _lib => widget.metronome.grooves;

  @override
  void initState() {
    super.initState();
    final g = _lib.byId(widget.grooveId);
    _missing = g == null;
    _g = g ?? Groove(id: 'none', name: '', steps: 1, hits: const {});
    _name = TextEditingController(text: _g.name);
    widget.metronome.addListener(_onMetronome);
  }

  @override
  void dispose() {
    widget.metronome.removeListener(_onMetronome);
    if (_playingId != null && widget.metronome.activeSong?.id == 'groove-preview') scheduleMicrotask(widget.metronome.stop);
    _name.dispose();
    super.dispose();
  }

  void _onMetronome() {
    if (mounted) setState(() {});
  }

  bool get _playing => widget.metronome.playing && widget.metronome.activeSong?.id == 'groove-preview';

  /// Saves [edited] (as a copy when this is a built-in) and keeps the sound in step.
  void _edit(Groove edited) {
    final saved = _lib.saveEdit(_g, edited);
    setState(() => _g = saved);
    if (_name.text != saved.name && saved.id != edited.id) _name.text = saved.name;
    widget.metronome.refreshDrums();
  }

  void _togglePlay() {
    final m = widget.metronome;
    if (_playing) {
      m.stop();
      return;
    }
    m.playSong(
      Song(id: 'groove-preview', name: _g.name, loop: true, sections: [
        SongSection(bars: 1, bpmStart: m.bpm.toDouble(), num: _g.num, den: _g.den, groove: _g.id),
      ]),
      loop: true,
    );
    _playingId = _g.id;
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (_missing) {
      return Scaffold(appBar: AppBar(), body: const Center(child: Text('This groove no longer exists.')));
    }
    final m = widget.metronome;
    final step = _playing && !m.position.countIn ? m.position.beat * _g.stepsPerBeat : null;
    return Scaffold(
      appBar: AppBar(
        title: Text(_g.isFill ? 'Fill' : 'Groove'),
        actions: [
          if (!_g.builtIn)
            IconButton(
              key: const Key('groove-delete'),
              tooltip: 'Delete this groove',
              icon: const Icon(Icons.delete_outline),
              onPressed: () {
                _lib.delete(_g.id);
                Navigator.pop(context);
              },
            ),
        ],
      ),
      body: ListView(
        padding: EdgeInsets.fromLTRB(16, 8, 16, 24 + sheetBottomInset(context)),
        children: [
          SelectAllOnFocus(
            child: TextField(
              key: const Key('groove-name'),
              controller: _name,
              enabled: !_g.builtIn,
              decoration: InputDecoration(
                labelText: 'Name',
                helperText: _g.builtIn ? 'Built in: change a step and your own copy is saved' : null,
              ),
              onChanged: (v) {
                final saved = _lib.saveEdit(_g, _g.copyWith(name: v));
                _g = saved;
              },
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              FilledButton.icon(
                key: const Key('groove-play'),
                onPressed: _togglePlay,
                icon: Icon(_playing ? Icons.stop : Icons.play_arrow),
                label: Text(_playing ? 'Stop' : 'Play'),
              ),
              const SizedBox(width: 12),
              Text('${m.bpm} BPM · ${_g.num}/${_g.den}',
                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ],
          ),
          const SizedBox(height: 16),
          GrooveGrid(
            groove: _g,
            onChanged: _edit,
            onPreview: m.previewDrum,
            playingStep: step,
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text('Grid', style: t.textTheme.labelLarge),
              for (final (spb, label) in const [(2, 'Eighths'), (3, 'Triplets'), (4, 'Sixteenths'), (6, 'Sixteenth triplets')])
                ChoiceChip(
                  key: Key('grid-spb-$spb'),
                  label: Text(label),
                  selected: _g.stepsPerBeat == spb,
                  onSelected: (_) => _edit(_g.regrid(spb, (_g.num * spb).clamp(1, maxGrooveSteps))),
                ),
            ],
          ),
          const SizedBox(height: 8),
          Row(
            children: [
              Text('Beats in the bar', style: t.textTheme.labelLarge),
              const Spacer(),
              IconButton(
                key: const Key('groove-beats-minus'),
                tooltip: 'Fewer beats',
                icon: const Icon(Icons.remove),
                onPressed: _g.num > 1
                    ? () => _edit(_g.copyWith(num: _g.num - 1, steps: (_g.num - 1) * _g.stepsPerBeat))
                    : null,
              ),
              Text('${_g.num}', style: t.textTheme.titleLarge),
              IconButton(
                key: const Key('groove-beats-plus'),
                tooltip: 'More beats',
                icon: const Icon(Icons.add),
                onPressed: (_g.num + 1) * _g.stepsPerBeat <= maxGrooveSteps
                    ? () => _edit(_g.copyWith(num: _g.num + 1, steps: (_g.num + 1) * _g.stepsPerBeat))
                    : null,
              ),
            ],
          ),
          const SizedBox(height: 4),
          Text(
            'Tap a step to switch it on or off. A groove longer than the bar is cut at the bar end; '
            'a shorter one repeats.',
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 16),
          OutlinedButton.icon(
            key: const Key('groove-duplicate'),
            onPressed: () {
              final c = _lib.duplicate(_g);
              Navigator.pushReplacement(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => GrooveEditorPage(grooveId: c.id, metronome: widget.metronome)),
              );
            },
            icon: const Icon(Icons.copy),
            label: const Text('Make a copy'),
          ),
        ],
      ),
    );
  }
}
