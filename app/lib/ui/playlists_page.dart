import 'package:flutter/material.dart';

import '../playlists/playlist.dart';
import '../songs/song.dart';
import '../state/playlist_runner.dart';
import '../state/playlists_controller.dart';
import '../state/songs_controller.dart';
import 'app_backdrop.dart';
import '../export/song_exporter.dart';
import 'batch_export_page.dart';
import 'breakpoints.dart';
import 'enter_confirms.dart';
import 'playlist_editor_page.dart';
import 'share_actions.dart';

/// Playlists: a list to create and play from. On a phone, tapping one opens its
/// editor; on a wide window the editor sits beside the list.
class PlaylistsPage extends StatefulWidget {
  const PlaylistsPage({
    super.key,
    required this.playlists,
    required this.songs,
    required this.runner,
    required this.share,
    required this.exporter,
  });
  final ShareActions share;
  final SongExporter exporter;
  final PlaylistsController playlists;
  final SongsController songs;
  final PlaylistRunner runner;

  @override
  State<PlaylistsPage> createState() => _PlaylistsPageState();
}

class _PlaylistsPageState extends State<PlaylistsPage> {
  String? _selectedId;

  PlaylistsController get playlists => widget.playlists;

  void _open(BuildContext context, Playlist p, {required bool wide}) {
    if (wide) {
      setState(() => _selectedId = p.id);
      return;
    }
    Navigator.of(context).push(backdropRoute(
      (_) => PlaylistEditorPage(
          playlistId: p.id, playlists: playlists, songs: widget.songs, runner: widget.runner),
    ));
  }

  void _exportMany(BuildContext context) {
    Navigator.of(context).push(backdropRoute(
      (_) => BatchExportPage(
          songs: widget.songs, metronome: widget.runner.controller, exporter: widget.exporter),
    ));
  }

  Widget _tile(BuildContext context, Playlist p, {required bool wide}) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final running = widget.runner.isRunning(p.id);
    final selected = wide && _selectedId == p.id;
    final n = p.resolve(widget.songs.byId).length;
    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
            color: running || selected ? cs.primary : cs.outlineVariant,
            width: running || selected ? 1.5 : 1),
      ),
      child: InkWell(
        key: Key('playlist-${p.id}'),
        borderRadius: BorderRadius.circular(16),
        onTap: () => _open(context, p, wide: wide),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(p.name.isEmpty ? 'Untitled' : p.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                    Text(
                      p.songIds.isEmpty
                          ? 'No songs yet'
                          : '$n ${n == 1 ? 'song' : 'songs'} · ${formatDuration(p.totalDuration(widget.songs.byId))}',
                      style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                key: Key('play-list-${p.id}'),
                tooltip: running ? 'Stop' : 'Play ${p.name}',
                onPressed: n == 0 ? null : () => running ? widget.runner.stop() : widget.runner.start(p),
                icon: Icon(running ? Icons.stop : Icons.play_arrow),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) {
                  if (v == 'share') widget.share.sharePlaylist(context, p);
                  if (v == 'dup') playlists.duplicate(p.id);
                  if (v == 'del') _confirmDelete(context, p);
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'share', child: Text('Share…')),
                  PopupMenuItem(value: 'dup', child: Text('Duplicate')),
                  PopupMenuItem(value: 'del', child: Text('Delete')),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Playlist p) async {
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
    if (ok == true) {
      if (_selectedId == p.id) setState(() => _selectedId = null);
      playlists.delete(p.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([playlists, widget.songs, widget.runner]),
      builder: (context, _) {
        final wide = MediaQuery.sizeOf(context).width >= twoColumnBreakpoint;
        if (!playlists.loaded) return const Center(child: CircularProgressIndicator());
        void create() => _open(context, playlists.create(), wide: wide);
        final tiles = [for (final p in playlists.playlists) _tile(context, p, wide: wide)];

        if (wide) {
          if (_selectedId != null && playlists.byId(_selectedId!) == null) _selectedId = null;
          return Row(
            children: [
              SizedBox(
                width: MediaQuery.sizeOf(context).width >= 1600 ? 400 : 340,
                child: Column(
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                      child: Row(
                        children: [
                          Expanded(child: Text('Playlists', style: t.textTheme.headlineMedium)),
                          TransferMenu(actions: widget.share, onExportAudio: () => _exportMany(context)),
                          FilledButton.icon(
                            key: const Key('new-playlist'),
                            style: FilledButton.styleFrom(minimumSize: const Size(0, 40)),
                            onPressed: create,
                            icon: const Icon(Icons.add),
                            label: const Text('New'),
                          ),
                        ],
                      ),
                    ),
                    Expanded(
                      child: tiles.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.all(24),
                              child: Text('No playlists yet. Create one to get started.',
                                  style: t.textTheme.bodyMedium
                                      ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16), children: tiles),
                    ),
                  ],
                ),
              ),
              const VerticalDivider(width: 1),
              Expanded(
                child: _selectedId == null
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(Icons.playlist_play, size: 48, color: t.colorScheme.outline),
                            const SizedBox(height: 12),
                            Text('Select a playlist to edit it',
                                key: const Key('no-selection'), style: t.textTheme.titleMedium),
                          ],
                        ),
                      )
                    : PlaylistEditorPage(
                        key: ValueKey('editor-$_selectedId'),
                        playlistId: _selectedId!,
                        playlists: playlists,
                        songs: widget.songs,
                        runner: widget.runner,
                        embedded: true,
                        onDeleted: () => setState(() => _selectedId = null),
                      ),
              ),
            ],
          );
        }

        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('new-playlist'),
            heroTag: null,
            onPressed: create,
            icon: const Icon(Icons.add),
            label: const Text('New playlist'),
          ),
          body: tiles.isEmpty
              ? Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 560),
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.playlist_play, size: 56, color: t.colorScheme.outline),
                          const SizedBox(height: 16),
                          Text('No playlists yet', style: t.textTheme.headlineSmall),
                          const SizedBox(height: 8),
                          Text('Put your songs in order and play them one after another.',
                              textAlign: TextAlign.center,
                              style: t.textTheme.bodyMedium
                                  ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                          const SizedBox(height: 20),
                          FilledButton.icon(
                            key: const Key('create-first-playlist'),
                            onPressed: create,
                            icon: const Icon(Icons.add),
                            label: const Text('Create your first playlist'),
                          ),
                          const SizedBox(height: 8),
                          TextButton(
                            key: const Key('import-empty'),
                            onPressed: () => widget.share.importFile(context),
                            child: const Text('Import from file…'),
                          ),
                        ],
                      ),
                    ),
                  ),
                )
              : centeredColumn(
                  560,
                  const EdgeInsets.fromLTRB(16, 16, 16, 96),
                  (padding) => ListView(
                      padding: padding,
                      children: [
                        Row(children: [
                          Expanded(child: Text('Playlists', style: t.textTheme.headlineMedium)),
                          TransferMenu(actions: widget.share, onExportAudio: () => _exportMany(context)),
                        ]),
                        const SizedBox(height: 4),
                        Text('Songs in order, played one after another.',
                            style: t.textTheme.bodyMedium
                                ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                        const SizedBox(height: 16),
                        ...tiles,
                      ],
                    )),
        );
      },
    );
  }
}
