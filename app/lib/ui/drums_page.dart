import 'package:flutter/material.dart';

import '../songs/song.dart';
import '../state/drums_controller.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import 'groove_grid.dart';
import 'groove_pages.dart';
import 'hold_repeat_button.dart';
import 'number_dialog.dart';
import 'select_all_on_focus.dart';

/// The Drums tab: build a drum arrangement out of sections that each run a set number of bars,
/// and play along to it.
class DrumsPage extends StatelessWidget {
  const DrumsPage({
    super.key,
    required this.drums,
    required this.metronome,
    required this.songs,
  });

  final DrumsController drums;
  final MetronomeController metronome;
  final SongsController songs;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: Listenable.merge([drums, metronome.grooves]),
      builder: (context, _) {
        final t = Theme.of(context);
        final cs = t.colorScheme;
        final cur = drums.current;
        final lib = metronome.grooves;
        final groove = lib.byId(cur.groove);
        final fill = lib.byId(cur.fill);
        final head = drums.playhead;
        final n = drums.sections.length;
        final nextIndex = head == null ? null : (head.section + 1) % n;
        final lastBar = head != null && head.bar == drums.sections[head.section].bars - 1;
        return centeredColumn(720, const EdgeInsets.fromLTRB(16, 12, 16, 24), (pad) => ListView(
              padding: pad,
              children: [
                Row(
                  children: [
                    Expanded(child: Text('Drums', style: t.textTheme.headlineSmall)),
                    FilledButton.icon(
                      key: const Key('drums-play'),
                      onPressed: drums.togglePlay,
                      icon: Icon(drums.playing ? Icons.stop : Icons.play_arrow),
                      label: Text(drums.playing ? 'Stop' : 'Play'),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _Tempo(metronome: metronome),
                const SizedBox(height: 12),
                SizedBox(
                  height: 44,
                  child: ListView(
                    scrollDirection: Axis.horizontal,
                    children: [
                      for (var i = 0; i < n; i++)
                        Padding(
                          padding: const EdgeInsets.only(right: 8),
                          child: ChoiceChip(
                            key: Key('jam-section-$i'),
                            label: Text(_chipText(drums.sections[i], i)),
                            selected: i == drums.selected,
                            avatar: head != null && head.section == i
                                ? const Icon(Icons.volume_up, size: 16)
                                : null,
                            onSelected: (_) => drums.select(i),
                          ),
                        ),
                      IconButton.filledTonal(
                        key: const Key('jam-add'),
                        tooltip: 'Add a section',
                        icon: const Icon(Icons.add),
                        onPressed: drums.addSection,
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 8),
                if (head != null) ...[
                  Row(children: [
                    Text('Bar ${head.bar + 1} / ${drums.sections[head.section].bars}',
                        key: const Key('jam-bar'), style: t.textTheme.titleMedium),
                    const Spacer(),
                    Text('Then ${_chipText(drums.sections[nextIndex!], nextIndex)}',
                        key: const Key('jam-then'),
                        style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                  ]),
                  const SizedBox(height: 6),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(3),
                    child: LinearProgressIndicator(
                      minHeight: 6,
                      value: (head.bar + 1) / drums.sections[head.section].bars,
                      color: lastBar && fill != null ? Palette.redTint : null,
                    ),
                  ),
                  const SizedBox(height: 8),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SelectAllOnFocus(
                          child: TextFormField(
                            key: ValueKey('jam-name-${drums.selected}'),
                            initialValue: cur.name,
                            decoration: const InputDecoration(labelText: 'Section name', hintText: 'For example Verse'),
                            onChanged: drums.rename,
                          ),
                        ),
                        const SizedBox(height: 12),
                        _Line(
                          label: 'Groove',
                          child: TextButton(
                            key: const Key('jam-groove'),
                            onPressed: () async {
                              final r = await pickGroove(context, lib, fills: false, current: cur.groove, noneLabel: 'None (silent)');
                              if (r != null) drums.setGroove(r.value);
                            },
                            child: Text(groove?.name ?? 'None'),
                          ),
                        ),
                        if (groove != null) ...[
                          const SizedBox(height: 8),
                          GrooveGrid(
                            groove: groove,
                            onChanged: (g) => drums.editGroove(groove, g),
                            onPreview: metronome.previewDrum,
                            playingStep: head != null && head.section == drums.selected
                                ? metronome.position.beat * groove.stepsPerBeat
                                : null,
                          ),
                          Align(
                            alignment: Alignment.centerLeft,
                            child: TextButton.icon(
                              key: const Key('jam-open-groove'),
                              onPressed: () => _openEditor(context, groove.id),
                              icon: const Icon(Icons.tune),
                              label: const Text('Grid size and name'),
                            ),
                          ),
                        ] else
                          Padding(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            child: Text('No groove: this section is silent (the click still plays).',
                                style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                          ),
                        const Divider(height: 24),
                        _Line(
                          label: 'Bars',
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            HoldRepeatButton(
                              key: const Key('jam-bars-minus'),
                              icon: Icons.remove,
                              label: 'Fewer bars',
                              size: 40,
                              onStep: () => drums.setBars((cur.bars - 1).clamp(1, maxBars)),
                            ),
                            InkWell(
                              key: const Key('jam-bars'),
                              borderRadius: BorderRadius.circular(8),
                              onTap: () async {
                                final v = await showNumberDialog(context,
                                    title: 'Number of bars', initial: cur.bars, min: 1, max: maxBars);
                                if (v != null) drums.setBars(v);
                              },
                              child: Container(
                                constraints: const BoxConstraints(minWidth: 56),
                                padding: const EdgeInsets.all(8),
                                alignment: Alignment.center,
                                child: Text('${cur.bars}', style: t.textTheme.titleLarge),
                              ),
                            ),
                            HoldRepeatButton(
                              key: const Key('jam-bars-plus'),
                              icon: Icons.add,
                              label: 'More bars',
                              size: 40,
                              onStep: () => drums.setBars((cur.bars + 1).clamp(1, maxBars)),
                            ),
                          ]),
                        ),
                        _Line(
                          label: 'Fill on the last bar',
                          child: TextButton(
                            key: const Key('jam-fill'),
                            onPressed: groove == null
                                ? null
                                : () async {
                                    final r = await pickGroove(context, lib, fills: true, current: cur.fill);
                                    if (r != null) drums.setFill(r.value);
                                  },
                            child: Text(fill?.name ?? 'None'),
                          ),
                        ),
                        _Line(
                          label: 'Click',
                          child: Switch(
                            key: const Key('jam-click'),
                            value: drums.jam.click,
                            onChanged: drums.setClick,
                          ),
                        ),
                        if (n > 1)
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              key: const Key('jam-remove'),
                              onPressed: drums.removeSelected,
                              icon: const Icon(Icons.delete_outline),
                              label: const Text('Remove this section'),
                            ),
                          ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: const Key('jam-save-song'),
                    onPressed: () {
                      final s = drums.playable;
                      final saved = Song(
                        id: songs.newId(),
                        name: 'Drum jam',
                        sections: [for (final x in s.sections) x.copyWith(countInBars: 0)],
                      );
                      songs.importSong(saved);
                      ScaffoldMessenger.of(context)
                        ..hideCurrentSnackBar()
                        ..showSnackBar(const SnackBar(content: Text('Saved as a song: Drum jam')));
                    },
                    icon: const Icon(Icons.library_add_outlined),
                    label: const Text('Save as a song'),
                  ),
                ),
              ],
            ));
      },
    );
  }

  void _openEditor(BuildContext context, String grooveId) {
    Navigator.push(
      context,
      MaterialPageRoute<void>(
        builder: (_) => GrooveEditorPage(grooveId: grooveId, metronome: metronome),
      ),
    );
  }
}

String _chipText(SongSection s, int i) {
  final name = s.name.trim().isEmpty ? 'Section ${i + 1}' : s.name.trim();
  return '$name · ${s.bars}';
}

class _Tempo extends StatelessWidget {
  const _Tempo({required this.metronome});
  final MetronomeController metronome;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: metronome,
      builder: (context, _) => Row(
        children: [
          Text('Tempo', style: t.textTheme.titleMedium),
          const Spacer(),
          Flexible(
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
          HoldRepeatButton(
            key: const Key('jam-bpm-minus'),
            icon: Icons.remove,
            label: 'Slower',
            size: 40,
            onStep: () => metronome.nudgeBpm(-1),
          ),
          InkWell(
            key: const Key('jam-bpm'),
            borderRadius: BorderRadius.circular(8),
            onTap: () async {
              final v = await showNumberDialog(context,
                  title: 'Tempo', initial: metronome.bpm, min: minBpm, max: maxBpm, suffix: 'BPM');
              if (v != null) metronome.setBpm(v);
            },
            child: Container(
              constraints: const BoxConstraints(minWidth: 72),
              padding: const EdgeInsets.all(8),
              alignment: Alignment.center,
              child: Text('${metronome.bpm}', style: t.textTheme.headlineSmall),
            ),
          ),
          HoldRepeatButton(
            key: const Key('jam-bpm-plus'),
            icon: Icons.add,
            label: 'Faster',
            size: 40,
            onStep: () => metronome.nudgeBpm(1),
          ),
          const SizedBox(width: 6),
          Text('BPM', style: t.textTheme.bodyMedium),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line({required this.label, required this.child});
  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 52),
        child: Row(children: [
          Expanded(child: Text(label, style: Theme.of(context).textTheme.bodyLarge)),
          Flexible(flex: 2, child: Align(alignment: Alignment.centerRight, child: FittedBox(fit: BoxFit.scaleDown, child: child))),
        ]),
      );
}
