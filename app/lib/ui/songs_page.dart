import 'package:flutter/material.dart';

import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import 'section_strip.dart';
import '../export/song_exporter.dart';
import 'export_page.dart';
import 'song_editor_page.dart';

/// The list of songs: create, open, play, duplicate, delete.
class SongsPage extends StatelessWidget {
  const SongsPage({
    super.key,
    required this.songs,
    required this.metronome,
    required this.exporter,
  });
  final SongExporter exporter;
  final SongsController songs;
  final MetronomeController metronome;

  void _open(BuildContext context, Song song) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => SongEditorPage(
          songId: song.id, songs: songs, metronome: metronome, exporter: exporter),
    ));
  }

  void _export(BuildContext context, Song song) {
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => ExportPage(song: song, metronome: metronome, exporter: exporter),
    ));
  }

  Future<void> _confirmDelete(BuildContext context, Song song) async {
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
    if (ok == true) {
      if (metronome.activeSong?.id == song.id) metronome.stop();
      songs.delete(song.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([songs, metronome]),
      builder: (context, _) {
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('new-song'),
            heroTag: null,
            onPressed: () => _open(context, songs.create()),
            icon: const Icon(Icons.add),
            label: const Text('New song'),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: !songs.loaded
                  ? const Center(child: CircularProgressIndicator())
                  : songs.songs.isEmpty
                      ? _Empty(onCreate: () => _open(context, songs.create()))
                      : ListView(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                          children: [
                            Text('Songs', style: t.textTheme.headlineMedium),
                            const SizedBox(height: 4),
                            Text('Sections with their own tempo, meter, bars and count-in.',
                                style: t.textTheme.bodyMedium
                                    ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
                            const SizedBox(height: 16),
                            for (final s in songs.songs) ...[
                              _SongTile(
                                song: s,
                                playing: metronome.activeSong?.id == s.id,
                                onOpen: () => _open(context, s),
                                onPlay: () => metronome.activeSong?.id == s.id
                                    ? metronome.stop()
                                    : metronome.playSong(s),
                                onDuplicate: () => songs.duplicate(s.id),
                                onExport: () => _export(context, s),
                                onDelete: () => _confirmDelete(context, s),
                              ),
                              const SizedBox(height: 10),
                            ],
                          ],
                        ),
            ),
          ),
        );
      },
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onCreate});
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.all(32),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.queue_music, size: 56, color: t.colorScheme.outline),
          const SizedBox(height: 16),
          Text('No songs yet', style: t.textTheme.headlineSmall),
          const SizedBox(height: 8),
          Text(
            'A song is a list of sections. Each section has its own tempo, '
            'time signature, number of bars and optional count-in.',
            textAlign: TextAlign.center,
            style: t.textTheme.bodyMedium?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
          const SizedBox(height: 20),
          FilledButton.icon(
            key: const Key('create-first-song'),
            onPressed: onCreate,
            icon: const Icon(Icons.add),
            label: const Text('Create your first song'),
          ),
        ],
      ),
    );
  }
}

class _SongTile extends StatelessWidget {
  const _SongTile({
    required this.song,
    required this.playing,
    required this.onOpen,
    required this.onPlay,
    required this.onDuplicate,
    required this.onExport,
    required this.onDelete,
  });

  final VoidCallback onExport;
  final Song song;
  final bool playing;
  final VoidCallback onOpen;
  final VoidCallback onPlay;
  final VoidCallback onDuplicate;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Card(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: playing ? cs.primary : cs.outlineVariant, width: playing ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 12),
          child: Column(
            children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(song.name.isEmpty ? 'Untitled' : song.name,
                        maxLines: 1, overflow: TextOverflow.ellipsis, style: t.textTheme.titleMedium),
                    const SizedBox(height: 2),
                    Text(
                      song.sections.isEmpty
                          ? song.summary
                          : '${song.summary} · ${formatDuration(song.duration)}',
                      style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                    ),
                  ],
                ),
              ),
              IconButton.filledTonal(
                key: Key('play-${song.id}'),
                tooltip: playing ? 'Stop' : 'Play ${song.name}',
                onPressed: song.sections.isEmpty ? null : onPlay,
                icon: Icon(playing ? Icons.stop : Icons.play_arrow),
              ),
              PopupMenuButton<String>(
                tooltip: 'More',
                onSelected: (v) => switch (v) {
                  'dup' => onDuplicate(),
                  'exp' => onExport(),
                  _ => onDelete(),
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'exp', child: Text('Export…')),
                  PopupMenuItem(value: 'dup', child: Text('Duplicate')),
                  PopupMenuItem(value: 'del', child: Text('Delete')),
                ],
              ),
            ],
          ),
          if (song.sections.isNotEmpty) ...[
            const SizedBox(height: 10),
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: SectionStrip(song: song, height: 8),
            ),
          ],
            ],
          ),
        ),
      ),
    );
  }
}
