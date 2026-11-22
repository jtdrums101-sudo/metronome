import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../engine/models.dart' show CueWord;
import '../songs/song.dart';
import '../state/meter.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import '../export/song_exporter.dart';
import 'export_page.dart';
import 'hold_repeat_button.dart';
import 'number_dialog.dart';
import 'section_strip.dart';
import '../theme/app_theme.dart';

/// Edit one song: name, repeat, and an ordered list of sections.
class SongEditorPage extends StatefulWidget {
  const SongEditorPage({
    super.key,
    required this.songId,
    required this.songs,
    required this.metronome,
    required this.exporter,
  });

  final SongExporter exporter;
  final String songId;
  final SongsController songs;
  final MetronomeController metronome;

  @override
  State<SongEditorPage> createState() => _SongEditorPageState();
}

class _SongEditorPageState extends State<SongEditorPage> {
  late final TextEditingController _name;
  final List<Key> _keys = [];
  int _keySeed = 0;

  Song? get _song => widget.songs.byId(widget.songId);

  Key _newKey() => ValueKey('section-${_keySeed++}');

  @override
  void initState() {
    super.initState();
    final song = _song;
    _name = TextEditingController(text: song?.name ?? '');
    for (var i = 0; i < (song?.sections.length ?? 0); i++) {
      _keys.add(_newKey());
    }
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _setSections(List<SongSection> sections) {
    widget.songs.update(_song!.copyWith(sections: sections));
  }

  void _updateSection(int i, SongSection s) {
    final list = [..._song!.sections];
    list[i] = s;
    _setSections(list);
  }

  void _add() {
    final list = _song!.sections;
    final base = list.isEmpty ? const SongSection() : list.last;
    _keys.add(_newKey());
    _setSections([...list, base.copyWith(name: '', countInBars: 0)]);
  }

  void _duplicate(int i) {
    final list = [..._song!.sections];
    _keys.insert(i + 1, _newKey());
    list.insert(i + 1, list[i]);
    _setSections(list);
  }

  void _delete(int i) {
    final list = [..._song!.sections]..removeAt(i);
    _keys.removeAt(i);
    _setSections(list);
  }

  void _reorder(int oldIndex, int newIndex) {
    if (newIndex > oldIndex) newIndex -= 1;
    final list = [..._song!.sections];
    list.insert(newIndex, list.removeAt(oldIndex));
    _keys.insert(newIndex, _keys.removeAt(oldIndex));
    _setSections(list);
  }

  Future<void> _confirmDelete() async {
    final song = _song!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete song?'),
        content: Text('"${song.name}" will be removed from this device. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    if (widget.metronome.activeSong?.id == song.id) widget.metronome.stop();
    widget.songs.delete(song.id);
    Navigator.of(context).pop();
  }

  String _positionText(Song song) {
    final m = widget.metronome;
    if (m.activeSong?.id != song.id) return '';
    final p = m.position;
    if (p.section >= song.sections.length) return '';
    final s = song.sections[p.section];
    if (p.countIn) return 'Count-in · bar ${p.bar + 1}/${s.countInBars}';
    return 'Section ${p.section + 1}/${song.sections.length} · bar ${p.bar + 1}/${s.bars} · beat ${p.beat + 1}';
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([widget.songs, widget.metronome]),
      builder: (context, _) {
        final song = _song;
        if (song == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('This song no longer exists.')),
          );
        }
        final m = widget.metronome;
        final playing = m.activeSong?.id == song.id;
        final t = Theme.of(context);
        final activeSection = playing ? m.position.section : -1;

        return Scaffold(
          appBar: AppBar(
            title: const Text('Edit song'),
            actions: [
              IconButton(
                key: const Key('export-song'),
                tooltip: 'Export…',
                onPressed: song.sections.isEmpty
                    ? null
                    : () => Navigator.of(context).push(MaterialPageRoute<void>(
                          builder: (_) => ExportPage(
                              song: song, metronome: widget.metronome, exporter: widget.exporter),
                        )),
                icon: const Icon(Icons.file_download_outlined),
              ),
              IconButton(
                key: const Key('delete-song'),
                tooltip: 'Delete song',
                onPressed: _confirmDelete,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          bottomNavigationBar: Material(
            color: t.colorScheme.surfaceContainerLowest,
            child: SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
                child: Row(
                  children: [
                    FilledButton.icon(
                      key: const Key('song-play'),
                      onPressed: song.sections.isEmpty
                          ? null
                          : () => playing ? m.stop() : m.playSong(song),
                      icon: Icon(playing ? Icons.stop : Icons.play_arrow),
                      label: Text(playing ? 'Stop' : 'Play song'),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Text(
                        playing ? _positionText(song) : '',
                        key: const Key('song-position'),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.bodyMedium,
                      ),
                    ),
                    Text(song.sections.isEmpty ? '' : '≈ ${formatDuration(song.duration)}',
                        style: t.textTheme.titleSmall
                            ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ReorderableListView.builder(
                buildDefaultDragHandles: false,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                onReorder: _reorder,
                header: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _Header(
                    song: song,
                    activeSection: activeSection,
                    nameController: _name,
                    onName: (v) => widget.songs.update(song.copyWith(name: v)),
                    onLoop: (v) => widget.songs.update(song.copyWith(loop: v)),
                  ),
                ),
                footer: Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton.icon(
                    key: const Key('add-section'),
                    onPressed: _add,
                    icon: const Icon(Icons.add),
                    label: const Text('Add section'),
                  ),
                ),
                itemCount: song.sections.length,
                itemBuilder: (context, i) => Padding(
                  key: _keys[i],
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _SectionCard(
                    index: i,
                    section: song.sections[i],
                    active: i == activeSection,
                    onChanged: (s) => _updateSection(i, s),
                    onDuplicate: () => _duplicate(i),
                    onDelete: () => _delete(i),
                  ),
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.song,
    required this.activeSection,
    required this.nameController,
    required this.onName,
    required this.onLoop,
  });

  final Song song;
  final int activeSection;
  final TextEditingController nameController;
  final ValueChanged<String> onName;
  final ValueChanged<bool> onLoop;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        TextField(
          key: const Key('song-name'),
          controller: nameController,
          onChanged: onName,
          style: t.textTheme.headlineSmall,
          decoration: const InputDecoration(labelText: 'Song name'),
        ),
        const SizedBox(height: 14),
        SectionStrip(song: song, height: 30, showNumbers: true, activeIndex: activeSection),
        const SizedBox(height: 10),
        Text(song.summary,
            style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        SwitchListTile(
          key: const Key('song-loop'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Repeat song'),
          subtitle: const Text('Start again from the top (no count-in the second time)'),
          value: song.loop,
          onChanged: onLoop,
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.index,
    required this.section,
    required this.active,
    required this.onChanged,
    required this.onDuplicate,
    required this.onDelete,
  });

  final int index;
  final SongSection section;
  final bool active;
  final ValueChanged<SongSection> onChanged;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  void _setTempo(double bpm) => onChanged(
      section.isRamp ? section.copyWith(bpmStart: bpm) : section.copyWith(bpmStart: bpm, bpmEnd: bpm));

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final s = section;
    final options = groupingOptions(s.num, s.den);

    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: active ? cs.primary : cs.outlineVariant, width: active ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 8, 8, 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ReorderableDragStartListener(
                  index: index,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.drag_indicator, color: cs.outline),
                  ),
                ),
                CircleAvatar(
                  radius: 13,
                  backgroundColor: Palette.section(index),
                  foregroundColor: Palette.background,
                  child: Text('${index + 1}', style: const TextStyle(fontSize: 13)),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: TextFormField(
                    initialValue: s.name,
                    onChanged: (v) => onChanged(s.copyWith(name: v)),
                    decoration: InputDecoration(
                      hintText: 'Section ${index + 1}',
                      border: InputBorder.none,
                      isDense: true,
                    ),
                    style: t.textTheme.titleMedium,
                  ),
                ),
                PopupMenuButton<String>(
                  tooltip: 'Section options',
                  onSelected: (v) => v == 'dup' ? onDuplicate() : onDelete(),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: 'dup', child: Text('Duplicate section')),
                    PopupMenuItem(value: 'del', child: Text('Delete section')),
                  ],
                ),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 20,
                    runSpacing: 14,
                    crossAxisAlignment: WrapCrossAlignment.end,
                    children: [
                      _Stepper(
                        label: 'Bars',
                        value: '${s.bars}',
                        unit: 'bars',
                        minusKey: Key('bars-minus-$index'),
                        plusKey: Key('bars-plus-$index'),
                        onMinus: () => onChanged(s.copyWith(bars: s.bars - 1)),
                        onPlus: () => onChanged(s.copyWith(bars: s.bars + 1)),
                        onTapValue: (ctx) async {
                          final v = await showNumberDialog(ctx,
                              title: 'Number of bars', initial: s.bars, min: 1, max: maxBars);
                          if (v != null) onChanged(s.copyWith(bars: v));
                        },
                      ),
                      _Stepper(
                        label: s.isRamp ? 'Tempo from' : 'Tempo',
                        value: '${s.bpmStart.round()}',
                        unit: 'BPM',
                        minusKey: Key('bpm-minus-$index'),
                        plusKey: Key('bpm-plus-$index'),
                        onMinus: () => _setTempo(s.bpmStart - 1),
                        onPlus: () => _setTempo(s.bpmStart + 1),
                        onTapValue: (ctx) async {
                          final v = await showNumberDialog(ctx,
                              title: 'Tempo',
                              initial: s.bpmStart.round(),
                              min: minSongBpm.round(),
                              max: maxSongBpm.round(),
                              suffix: 'BPM');
                          if (v != null) _setTempo(v.toDouble());
                        },
                      ),
                      if (s.isRamp)
                        _Stepper(
                          label: 'to',
                          value: '${s.bpmEnd.round()}',
                          unit: 'BPM',
                          onMinus: () => onChanged(s.copyWith(bpmEnd: s.bpmEnd - 1)),
                          onPlus: () => onChanged(s.copyWith(bpmEnd: s.bpmEnd + 1)),
                          onTapValue: (ctx) async {
                            final v = await showNumberDialog(ctx,
                                title: 'End tempo',
                                initial: s.bpmEnd.round(),
                                min: minSongBpm.round(),
                                max: maxSongBpm.round(),
                                suffix: 'BPM');
                            if (v != null) onChanged(s.copyWith(bpmEnd: v.toDouble()));
                          },
                        ),
                      FilterChip(
                        key: Key('ramp-$index'),
                        label: const Text('Gradual change'),
                        selected: s.isRamp,
                        onSelected: (on) => onChanged(on
                            ? s.copyWith(
                                bpmEnd: s.bpmStart + 20 <= maxSongBpm
                                    ? s.bpmStart + 20
                                    : s.bpmStart - 20)
                            : s.copyWith(bpmEnd: s.bpmStart)),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 10,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text('Meter', style: t.textTheme.labelLarge),
                      DropdownButton<int>(
                        key: Key('num-$index'),
                        value: s.num,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (var n = 1; n <= 16; n++) DropdownMenuItem(value: n, child: Text('$n')),
                        ],
                        onChanged: (n) => n == null ? null : onChanged(s.withMeter(n, s.den)),
                      ),
                      const Text('/'),
                      DropdownButton<int>(
                        key: Key('den-$index'),
                        value: s.den,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final d in allowedDenominators)
                            DropdownMenuItem(value: d, child: Text('$d')),
                        ],
                        onChanged: (d) => d == null ? null : onChanged(s.withMeter(s.num, d)),
                      ),
                    ],
                  ),
                  if (options.isNotEmpty) ...[
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      children: [
                        ChoiceChip(
                          key: Key('group-straight-$index'),
                          label: const Text('Straight'),
                          selected: s.groups.isEmpty,
                          onSelected: (_) => onChanged(s.copyWith(groups: const <int>[])),
                        ),
                        for (final g in options)
                          ChoiceChip(
                            label: Text(groupingLabel(g)),
                            selected: listEquals(g, s.groups),
                            onSelected: (_) => onChanged(s.copyWith(groups: g)),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 14),
                  Text('Subdivision', style: t.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final (n, label) in const [(1, 'Off'), (2, '2'), (3, '3'), (4, '4'), (6, '6')])
                        ChoiceChip(
                          label: Text(label),
                          selected: s.subdiv == n,
                          onSelected: (_) => onChanged(s.copyWith(subdiv: n)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Text('Count-in before this section', style: t.textTheme.labelLarge),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      for (final (n, label) in const [(0, 'None'), (1, '1 bar'), (2, '2 bars'), (4, '4 bars')])
                        ChoiceChip(
                          key: Key('countin-$index-$n'),
                          label: Text(label),
                          selected: s.countInBars == n,
                          onSelected: (_) => onChanged(s.copyWith(countInBars: n)),
                        ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 12,
                    runSpacing: 4,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Tooltip(
                        message: 'Spoken during the last two beats before this section starts',
                        child: Text('Voice announces', style: t.textTheme.labelLarge),
                      ),
                      DropdownButton<CueWord?>(
                        key: Key('cue-$index'),
                        value: s.cue,
                        underline: const SizedBox.shrink(),
                        items: [
                          const DropdownMenuItem<CueWord?>(value: null, child: Text('Nothing')),
                          for (final w in CueWord.values)
                            DropdownMenuItem<CueWord?>(value: w, child: Text(w.label)),
                        ],
                        onChanged: (w) =>
                            onChanged(w == null ? s.copyWith(clearCue: true) : s.copyWith(cue: w)),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Stepper extends StatelessWidget {
  const _Stepper({
    required this.label,
    required this.value,
    required this.onMinus,
    required this.onPlus,
    required this.onTapValue,
    this.unit,
    this.minusKey,
    this.plusKey,
  });

  final String label;
  final String value;
  final String? unit;
  final VoidCallback onMinus;
  final VoidCallback onPlus;
  final Future<void> Function(BuildContext context) onTapValue;
  final Key? minusKey;
  final Key? plusKey;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(label, style: t.textTheme.labelLarge),
        const SizedBox(height: 6),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            KeyedSubtree(
              key: minusKey,
              child: HoldRepeatButton(
                  icon: Icons.remove, label: '$label less', size: 40, onStep: onMinus),
            ),
            InkWell(
              borderRadius: BorderRadius.circular(8),
              onTap: () => onTapValue(context),
              child: Container(
                constraints: const BoxConstraints(minWidth: 58),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                alignment: Alignment.center,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(value, style: t.textTheme.titleLarge),
                    if (unit != null)
                      Text(unit!,
                          style: t.textTheme.labelSmall
                              ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                  ],
                ),
              ),
            ),
            KeyedSubtree(
              key: plusKey,
              child: HoldRepeatButton(
                  icon: Icons.add, label: '$label more', size: 40, onStep: onPlus),
            ),
          ],
        ),
      ],
    );
  }
}
