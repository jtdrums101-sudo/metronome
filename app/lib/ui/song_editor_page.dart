import 'package:flutter/material.dart';

import '../export/song_exporter.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import '../theme/app_theme.dart';
import 'app_backdrop.dart';
import 'breakpoints.dart';
import 'enter_confirms.dart';
import 'export_page.dart';
import 'keyboard.dart';
import 'section_form.dart';
import 'section_strip.dart';
import 'settings_sheet.dart';
import 'select_all_on_focus.dart';

/// Edit one song: name, repeat, and an ordered list of sections.
class SongEditorPage extends StatefulWidget {
  const SongEditorPage({
    super.key,
    required this.songId,
    required this.songs,
    required this.metronome,
    required this.exporter,
    this.embedded = false,
    this.onDeleted,
  });

  /// Inside the Songs screen's right-hand pane: no app bar, no back navigation.
  final bool embedded;

  /// Called after the song was deleted from an embedded editor.
  final VoidCallback? onDeleted;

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

  /// Wide windows: the section whose settings are open inline.
  Key? _openKey;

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
    if (_openKey == _keys[i]) _openKey = null;
    _keys.removeAt(i);
    _setSections(list);
  }

  Future<void> _confirmDeleteSection(int i) async {
    final name = _song!.sections[i].name.isEmpty ? 'Section ${i + 1}' : _song!.sections[i].name;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => EnterConfirms(
        onConfirm: () => Navigator.pop(ctx, true),
        child: AlertDialog(
        title: const Text('Delete section?'),
        content: Text('"$name" will be removed from this song.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            autofocus: true, // Enter confirms
            onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
      ),
    );
    if (ok == true && mounted) {
      _delete(i);
    }
    return;
  }

  SongSection _readSection(int i) => _song!.sections[i];

  /// Phones: a sheet with one large control per line.
  void _openSectionSheet(int i) {
    final key = _keys[i];
    showSettingsSheet(
      context,
      title: 'Section ${i + 1}',
      listenable: widget.songs,
      leading: CircleAvatar(
        radius: 14,
        backgroundColor: Palette.section(sectionColorIndexes(_song!.sections)[i]),
        foregroundColor: Palette.background,
        child: Text('${i + 1}', style: const TextStyle(fontSize: 13)),
      ),
      trailing: IconButton(
        key: const Key('sheet-delete-section'),
        tooltip: 'Delete section',
        icon: const Icon(Icons.delete_outline),
        onPressed: () async {
          Navigator.of(context).pop();
          final idx = _keys.indexOf(key);
          if (idx >= 0) await _confirmDeleteSection(idx);
        },
      ),
      body: (ctx) {
        final idx = _keys.indexOf(key);
        if (idx < 0) return const SizedBox.shrink();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SelectAllOnFocus(child: TextFormField(
              key: const Key('section-name'),
              initialValue: _readSection(idx).name,
              onTapOutside: closeKeyboard,
              textInputAction: TextInputAction.done,
              onFieldSubmitted: closeKeyboard,
              onChanged: (v) => _updateSection(idx, _readSection(idx).copyWith(name: v)),
              decoration: const InputDecoration(labelText: 'Name', hintText: 'For example Verse'),
            )),
            const SizedBox(height: 8),
            SectionForm(
              index: idx,
              listenable: widget.songs,
              read: () => _readSection(_keys.indexOf(key)),
              write: (s) => _updateSection(_keys.indexOf(key), s),
          metronome: widget.metronome,
            ),
          ],
        );
      },
    );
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
      builder: (ctx) => EnterConfirms(
        onConfirm: () => Navigator.pop(ctx, true),
        child: AlertDialog(
        title: const Text('Delete song?'),
        content: Text('"${song.name}" will be removed from this device. This cannot be undone.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            autofocus: true, // Enter confirms
            onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
      ),
    );
    if (ok != true || !mounted) return;
    if (widget.metronome.activeSong?.id == song.id) widget.metronome.stop();
    widget.songs.delete(song.id);
    if (widget.embedded) {
      widget.onDeleted?.call();
    } else {
      Navigator.of(context).pop();
    }
  }

  String _positionText(Song song) {
    final m = widget.metronome;
    if (m.activeSong?.id != song.id) return '';
    final p = m.position;
    if (p.section >= song.sections.length) return '';
    final s = song.sections[p.section];
    final jump = m.pendingSection;
    if (jump != null) return 'Going to section ${jump + 1} at the end of the bar';
    if (p.countIn) return 'Count-in · bar ${p.bar + 1}/${s.countInBars}';
    return 'Section ${p.section + 1}/${song.sections.length} · bar ${p.bar + 1}/${s.bars} · beat ${p.beat + 1}';
  }

  /// The settings of the selected section, beside the list (very wide windows).
  Widget _sectionPanel(Song song, Key? selKey) {
    final t = Theme.of(context);
    final idx = selKey == null ? -1 : _keys.indexOf(selKey);
    if (idx < 0 || idx >= song.sections.length) {
      return Padding(
        padding: const EdgeInsets.all(32),
        child: Center(
          child: Text('Add a section to edit its settings',
              key: const Key('no-section'),
              style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        ),
      );
    }
    final section = song.sections[idx];
    final key = selKey!;
    return Card(
      key: const Key('section-panel'),
      margin: const EdgeInsets.fromLTRB(12, 8, 24, 24),
      child: ListView(
        key: ValueKey('panel-$key'),
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
        children: [
          Row(
            children: [
              CircleAvatar(
                radius: 14,
                backgroundColor: Palette.section(sectionColorIndexes(song.sections)[idx]),
                foregroundColor: Palette.background,
                child: Text('${idx + 1}', style: const TextStyle(fontSize: 13)),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  section.name.isEmpty ? 'Section ${idx + 1}' : section.name,
                  style: t.textTheme.titleLarge,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          SelectAllOnFocus(child: TextFormField(
            key: Key('section-name-$idx'),
            initialValue: section.name,
            onTapOutside: closeKeyboard,
            textInputAction: TextInputAction.done,
            onFieldSubmitted: closeKeyboard,
            onChanged: (v) => _updateSection(_keys.indexOf(key), _readSection(_keys.indexOf(key)).copyWith(name: v)),
            decoration: const InputDecoration(labelText: 'Name', hintText: 'For example Verse'),
          )),
          const SizedBox(height: 8),
          SectionForm(
            index: idx,
            listenable: widget.songs,
            read: () => _readSection(_keys.indexOf(key)),
            write: (s) => _updateSection(_keys.indexOf(key), s),
          metronome: widget.metronome,
          ),
        ],
      ),
    );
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

        final actions = <Widget>[
          IconButton(
            key: const Key('export-song'),
            tooltip: 'Export…',
            onPressed: song.sections.isEmpty
                ? null
                : () => Navigator.of(context).push(backdropRoute(
                      (_) => ExportPage(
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
        ];

        // Wide windows show the selected section's settings in a pane beside the list
        // (narrower wide windows open them inline in the list, phones in a sheet).
        final split = widget.embedded && MediaQuery.sizeOf(context).width >= splitEditorBreakpoint;
        final selKey = _keys.contains(_openKey) ? _openKey : (_keys.isEmpty ? null : _keys.first);
        Widget sectionList(EdgeInsets padding) => ReorderableListView.builder(
                buildDefaultDragHandles: false,
                padding: padding,
                onReorder: _reorder,
                header: Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: _Header(
                    song: song,
                    activeSection: activeSection,
                    actions: widget.embedded ? actions : const [],
                    nameController: _name,
                    onName: (v) => widget.songs.update(song.copyWith(name: v)),
                    onLoop: (v) => widget.songs.update(song.copyWith(loop: v)),
                    onDrums: (v) => widget.songs.update(song.copyWith(drums: v, click: v ? song.click : true)),
                    onClick: (v) => widget.songs.update(song.copyWith(click: v, drums: v ? song.drums : true)),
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
                itemBuilder: (context, i) {
                  final wide = MediaQuery.sizeOf(context).width >= phoneBreakpoint;
                  final open = wide && !split && _openKey == _keys[i];
                  return Padding(
                    key: _keys[i],
                    padding: const EdgeInsets.only(bottom: 10),
                    child: _SectionRow(
                      index: i,
                      colorIndex: sectionColorIndexes(song.sections)[i],
                      section: song.sections[i],
                      active: i == activeSection,
                      playing: playing,
                      onPlay: () => playing ? m.jumpToSection(i) : m.playSong(song, fromSection: i),
                      expanded: open,
                      selected: split && _keys[i] == selKey,
                      form: open
                          ? Column(
                              children: [
                                SelectAllOnFocus(child: TextFormField(
                                  key: Key('section-name-$i'),
                                  initialValue: song.sections[i].name,
                                  onTapOutside: closeKeyboard,
                                  textInputAction: TextInputAction.done,
                                  onFieldSubmitted: closeKeyboard,
                                  onChanged: (v) => _updateSection(i, _readSection(i).copyWith(name: v)),
                                  decoration: const InputDecoration(
                                      labelText: 'Name', hintText: 'For example Verse'),
                                )),
                                const SizedBox(height: 4),
                                SectionForm(
                                  index: i,
                                  listenable: widget.songs,
                                  read: () => _readSection(i),
                                  write: (s) => _updateSection(i, s),
                                  metronome: widget.metronome,
                                ),
                              ],
                            )
                          : null,
                      onTap: () {
                        if (split) {
                          setState(() => _openKey = _keys[i]);
                        } else if (wide) {
                          setState(() => _openKey = open ? null : _keys[i]);
                        } else {
                          _openSectionSheet(i);
                        }
                      },
                      onDuplicate: () => _duplicate(i),
                      onDelete: () => _confirmDeleteSection(i),
                    ),
                  );
                },
              );

        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: widget.embedded ? null : AppBar(title: const Text('Edit song'), actions: actions),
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
                    if (playing) ...[
                      const SizedBox(width: 4),
                      IconButton(
                        key: const Key('prev-section'),
                        tooltip: 'Previous section',
                        onPressed: m.previousSection,
                        icon: const Icon(Icons.skip_previous),
                      ),
                      IconButton(
                        key: const Key('next-section'),
                        tooltip: 'Next section',
                        onPressed: m.nextSection,
                        icon: const Icon(Icons.skip_next),
                      ),
                    ],
                    const SizedBox(width: 8),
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
          body: split
              ? Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 3,
                      child: sectionList(const EdgeInsets.fromLTRB(24, 8, 12, 24)),
                    ),
                    Expanded(flex: 2, child: _sectionPanel(song, selKey)),
                  ],
                )
              : centeredColumn(640, const EdgeInsets.fromLTRB(16, 8, 16, 24), sectionList),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({
    required this.song,
    required this.activeSection,
    required this.actions,
    required this.nameController,
    required this.onName,
    required this.onLoop,
    required this.onDrums,
    required this.onClick,
  });

  final ValueChanged<bool> onDrums;
  final ValueChanged<bool> onClick;
  final Song song;
  final int activeSection;
  final List<Widget> actions;
  final TextEditingController nameController;
  final ValueChanged<String> onName;
  final ValueChanged<bool> onLoop;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(
              child: SelectAllOnFocus(child: TextField(
                key: const Key('song-name'),
                controller: nameController,
                onTapOutside: closeKeyboard,
                textInputAction: TextInputAction.done,
                onSubmitted: closeKeyboard,
                onChanged: onName,
                style: t.textTheme.headlineSmall,
                decoration: const InputDecoration(labelText: 'Song name'),
              )),
            ),
            ...actions,
          ],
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
        if (song.hasDrums) ...[
          SwitchListTile(
            key: const Key('song-drums'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Play the drums'),
            subtitle: const Text('The grooves you gave the sections'),
            value: song.drums,
            onChanged: onDrums,
          ),
          SwitchListTile(
            key: const Key('song-click'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Play the click'),
            subtitle: const Text('Turn it off to practise with the drums alone'),
            value: song.click,
            onChanged: onClick,
          ),
        ],
      ],
    );
  }
}

/// First line of a row: bars, tempo and meter.
String _sectionSummary(SongSection s) {
  final tempo = s.isRamp ? '${s.bpmStart.round()} to ${s.bpmEnd.round()} BPM' : '${s.bpmStart.round()} BPM';
  return '${s.bars} bars · $tempo · ${meterText(s)}';
}

/// Second line, only when there is something to say: count-in, subdivision, voice.
String _sectionExtras(SongSection s) => [
      if (s.countInBars > 0) 'Count-in ${s.countInBars}',
      if (s.subdiv > 1) '${s.subdiv} per beat',
      if (s.groove != null) 'Drums',
      if (s.cue != null) 'Says ${s.cue!.label}',
    ].join(' · ');

/// One section as a simple row; tap to edit (a sheet on phones, inline when wide).
class _SectionRow extends StatelessWidget {
  const _SectionRow({
    required this.index,
    required this.colorIndex,
    required this.section,
    required this.active,
    required this.playing,
    required this.expanded,
    this.selected = false,
    required this.form,
    required this.onTap,
    required this.onPlay,
    required this.onDuplicate,
    required this.onDelete,
  });

  final int index;

  /// Palette index; sections with the same name share one.
  final int colorIndex;
  final SongSection section;
  final bool active;

  /// A song is playing: the button jumps instead of starting.
  final bool playing;
  final bool expanded;

  /// Wide windows: this row's settings are showing in the pane beside the list.
  final bool selected;
  final Widget? form;
  final VoidCallback onTap;
  final VoidCallback onPlay;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final color = Palette.section(colorIndex);
    final name = section.name.isEmpty ? 'Section ${index + 1}' : section.name;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: active ? cs.primary : (expanded || selected ? color : cs.outlineVariant),
            width: active || expanded || selected ? 1.5 : 1),
      ),
      child: Column(
        children: [
          InkWell(
            key: Key('section-row-$index'),
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: ConstrainedBox(
              constraints: const BoxConstraints(minHeight: 68),
              child: Row(
                children: [
                  ReorderableDragStartListener(
                    index: index,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                      child: Icon(Icons.drag_indicator, color: cs.outline),
                    ),
                  ),
                  CircleAvatar(
                    radius: 14,
                    backgroundColor: color,
                    foregroundColor: Palette.background,
                    child: Text('${index + 1}', style: const TextStyle(fontSize: 13)),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                          const SizedBox(height: 2),
                          Text(_sectionSummary(section),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                          if (_sectionExtras(section).isNotEmpty)
                            Text(_sectionExtras(section),
                                key: Key('section-extras-$index'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: t.textTheme.bodySmall?.copyWith(color: cs.primary)),
                        ],
                      ),
                    ),
                  ),
                  IconButton(
                    key: Key('play-section-$index'),
                    tooltip: playing ? 'Jump here at the end of the bar' : 'Play from here (with count-in)',
                    visualDensity: VisualDensity.compact,
                    onPressed: onPlay,
                    icon: Icon(playing ? Icons.skip_next : Icons.play_arrow),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'Section options',
                    onOpened: closeKeyboard,
                    onSelected: (v) => v == 'dup' ? onDuplicate() : onDelete(),
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'dup', child: Text('Duplicate section')),
                      PopupMenuItem(value: 'del', child: Text('Delete section')),
                    ],
                  ),
                  if (expanded)
                    Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: Icon(Icons.expand_less, color: cs.outline),
                    )
                  else
                    const SizedBox(width: 4),
                ],
              ),
            ),
          ),
          if (form != null) Padding(padding: const EdgeInsets.fromLTRB(16, 0, 16, 12), child: form),
        ],
      ),
    );
  }
}
