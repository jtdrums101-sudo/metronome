import 'package:flutter/material.dart';

import '../playlists/playlist.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../state/playlist_runner.dart';
import '../state/playlists_controller.dart';
import '../state/songs_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import 'enter_confirms.dart';
import 'keyboard.dart';
import 'section_strip.dart';
import 'settings_sheet.dart';
import 'select_all_on_focus.dart';

/// Edit one playlist (name, songs in order, pause) and play it.
class PlaylistEditorPage extends StatefulWidget {
  const PlaylistEditorPage({
    super.key,
    required this.playlistId,
    required this.playlists,
    required this.songs,
    required this.runner,
    this.embedded = false,
    this.onDeleted,
  });

  final String playlistId;
  final PlaylistsController playlists;
  final SongsController songs;
  final PlaylistRunner runner;

  /// Inside the right-hand pane of the Playlists screen: no app bar.
  final bool embedded;
  final VoidCallback? onDeleted;

  @override
  State<PlaylistEditorPage> createState() => _PlaylistEditorPageState();
}

class _PlaylistEditorPageState extends State<PlaylistEditorPage> {
  late final TextEditingController _name;

  Playlist? get _list => widget.playlists.byId(widget.playlistId);
  MetronomeController get _metronome => widget.runner.controller;

  @override
  void initState() {
    super.initState();
    _name = TextEditingController(text: _list?.name ?? '');
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(Playlist p) => widget.playlists.update(p);

  Future<void> _addSong() async {
    final all = widget.songs.songs;
    if (all.isEmpty) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Create a song first, on the Songs tab.')));
      return;
    }
    final r = await showChoiceSheet<String>(
      context,
      title: 'Add a song',
      options: [for (final s in all) (s.id, s.name.isEmpty ? 'Untitled' : s.name)],
      current: '',
    );
    if (r != null) widget.playlists.addSong(widget.playlistId, r.value);
  }

  Future<void> _confirmDelete() async {
    final p = _list!;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => EnterConfirms(
        onConfirm: () => Navigator.pop(ctx, true),
        child: AlertDialog(
        title: const Text('Delete playlist?'),
        content: Text('"${p.name}" will be removed. Your songs stay.'),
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
    widget.playlists.delete(p.id);
    if (widget.embedded) {
      widget.onDeleted?.call();
    } else {
      Navigator.of(context).pop();
    }
  }

  String _status(PlaylistRunner r) {
    final cur = r.currentSong?.name ?? '';
    switch (r.phase) {
      case RunPhase.playing:
        return 'Playing ${r.index + 1} of ${r.count} · $cur';
      case RunPhase.pausing:
        final next = r.nextSong?.name ?? '';
        return 'Next: $next in ${r.countdown} s';
      case RunPhase.waiting:
        return 'Waiting · press Next for ${r.nextSong?.name ?? 'the next song'}';
      case RunPhase.finished:
        return 'Finished';
      case RunPhase.idle:
        return '';
    }
  }

  Widget _transport(BuildContext context, Playlist p) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final r = widget.runner;
    final mine = r.isRunning(p.id);
    final playable = p.resolve(widget.songs.byId).any((s) => s.sections.isNotEmpty);
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (mine || (r.phase == RunPhase.finished && r.playlistId == p.id)) ...[
              Text(_status(r),
                  key: const Key('run-status'),
                  style: t.textTheme.titleSmall?.copyWith(color: Palette.redTint)),
              const SizedBox(height: 12),
            ],
            if (!mine)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  key: const Key('play-playlist'),
                  onPressed: playable ? () => r.start(p) : null,
                  icon: const Icon(Icons.play_arrow),
                  label: const Text('Play setlist'),
                ),
              )
            else
              Row(
                children: [
                  IconButton.filledTonal(
                    key: const Key('run-previous'),
                    tooltip: 'Previous song',
                    onPressed: r.previous,
                    icon: const Icon(Icons.skip_previous),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: FilledButton.icon(
                      key: const Key('stop-playlist'),
                      onPressed: r.stop,
                      icon: const Icon(Icons.stop),
                      label: const Text('Stop'),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filledTonal(
                    key: const Key('run-next'),
                    tooltip: 'Next song',
                    onPressed: r.next,
                    icon: const Icon(Icons.skip_next),
                  ),
                ],
              ),
            if (!playable && p.songIds.isNotEmpty) ...[
              const SizedBox(height: 8),
              Text('These songs have no sections yet.',
                  style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
            ],
          ],
        ),
      ),
    );
  }

  Widget _entry(BuildContext context, Playlist p, int i) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final song = widget.songs.byId(p.songIds[i]);
    final r = widget.runner;
    final current = r.isRunning(p.id) && r.running && _isCurrent(p, i);
    return Card(
      key: ValueKey('entry-$i-${p.songIds[i]}'),
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: current ? cs.primary : cs.outlineVariant, width: current ? 1.5 : 1),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                ReorderableDragStartListener(
                  index: i,
                  child: Padding(
                    padding: const EdgeInsets.all(8),
                    child: Icon(Icons.drag_handle, color: cs.outline),
                  ),
                ),
                SizedBox(width: 22, child: Text('${i + 1}', style: t.textTheme.titleSmall)),
                Expanded(
                  child: Text(song == null || song.name.isEmpty ? 'Untitled' : song.name,
                      maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                ),
                IconButton(
                  key: Key('play-from-$i'),
                  tooltip: 'Play from here',
                  onPressed: song == null || song.sections.isEmpty ? null : () => r.start(p, from: i),
                  icon: const Icon(Icons.play_arrow),
                ),
                IconButton(
                  key: Key('remove-$i'),
                  tooltip: 'Remove from playlist',
                  onPressed: () => widget.playlists.removeAt(p.id, i),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
            if (song != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 12, 0),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      song.sections.isEmpty
                          ? song.summary
                          : '${song.summary} · ${formatDuration(song.duration)}',
                      style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                    if (song.sections.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      SectionStrip(song: song, height: 6),
                    ],
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  /// Index in the playlist of the song being played (the runner skips unplayable ones).
  bool _isCurrent(Playlist p, int i) {
    final r = widget.runner;
    var playableBefore = 0;
    for (var k = 0; k < i; k++) {
      final s = widget.songs.byId(p.songIds[k]);
      if (s != null && s.sections.isNotEmpty) playableBefore++;
    }
    final s = widget.songs.byId(p.songIds[i]);
    return s != null && s.sections.isNotEmpty && r.index == playableBefore && r.phase == RunPhase.playing;
  }

  Widget _settings(BuildContext context, Playlist p) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Card(
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
        child: Column(
          children: [
            SwitchListTile(
              key: const Key('auto-advance'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Start the next song by itself'),
              subtitle: Text(p.autoAdvance ? 'After the pause below' : 'Wait for you to press Next',
                  style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              value: p.autoAdvance,
              onChanged: (v) => _set(p.copyWith(autoAdvance: v)),
            ),
            if (p.autoAdvance)
              Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Pause between songs', style: t.textTheme.bodyLarge),
                        Text(p.pauseSeconds == 0 ? 'No pause' : '${p.pauseSeconds} s pause',
                            key: const Key('pause-text'),
                            style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                      ],
                    ),
                  ),
                  IconButton.filledTonal(
                    key: const Key('pause-less'),
                    tooltip: 'Shorter pause',
                    onPressed: p.pauseSeconds > 0 ? () => _set(p.copyWith(pauseSeconds: p.pauseSeconds - 1)) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  const SizedBox(width: 6),
                  IconButton.filledTonal(
                    key: const Key('pause-more'),
                    tooltip: 'Longer pause',
                    onPressed: p.pauseSeconds < maxPauseSeconds
                        ? () => _set(p.copyWith(pauseSeconds: p.pauseSeconds + 1))
                        : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([widget.playlists, widget.songs, widget.runner, _metronome]),
      builder: (context, _) {
        final p = _list;
        if (p == null) {
          return const Scaffold(body: SizedBox.shrink());
        }
        final total = p.totalDuration(widget.songs.byId);
        final n = p.resolve(widget.songs.byId).length;
        final body = centeredColumn(
          widget.embedded ? 840 : 560,
          const EdgeInsets.fromLTRB(16, 16, 16, 32),
          (padding) => ListView(
              padding: padding,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: SelectAllOnFocus(child: TextField(
                        key: const Key('playlist-name'),
                        controller: _name,
                        onTapOutside: closeKeyboard,
                        textInputAction: TextInputAction.done,
                        onSubmitted: closeKeyboard,
                        onChanged: (v) => _set(p.copyWith(name: v)),
                        decoration: const InputDecoration(labelText: 'Name'),
                      )),
                    ),
                    if (widget.embedded)
                      IconButton(
                        key: const Key('delete-playlist'),
                        tooltip: 'Delete playlist',
                        onPressed: _confirmDelete,
                        icon: const Icon(Icons.delete_outline),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                Text(
                  p.songIds.isEmpty
                      ? 'No songs yet'
                      : '$n ${n == 1 ? 'song' : 'songs'} · ${formatDuration(total)}',
                  key: const Key('playlist-summary'),
                  style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
                ),
                const SizedBox(height: 16),
                _transport(context, p),
                const SizedBox(height: 16),
                if (p.songIds.isNotEmpty)
                  ReorderableListView(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    onReorder: (a, b) => widget.playlists.reorder(p.id, a, b),
                    children: [for (var i = 0; i < p.songIds.length; i++) _entry(context, p, i)],
                  ),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton.icon(
                    key: const Key('add-song'),
                    onPressed: _addSong,
                    icon: const Icon(Icons.add),
                    label: const Text('Add song'),
                  ),
                ),
                const SizedBox(height: 16),
                _settings(context, p),
              ],
            ));
        if (widget.embedded) return body;
        return Scaffold(
          backgroundColor: Colors.transparent,
          appBar: AppBar(
            title: Text(p.name.isEmpty ? 'Playlist' : p.name),
            actions: [
              IconButton(
                key: const Key('delete-playlist'),
                tooltip: 'Delete playlist',
                onPressed: _confirmDelete,
                icon: const Icon(Icons.delete_outline),
              ),
            ],
          ),
          body: body,
        );
      },
    );
  }
}
