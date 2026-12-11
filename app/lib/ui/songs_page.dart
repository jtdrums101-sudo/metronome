import 'package:flutter/material.dart';

import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import 'section_strip.dart';
import '../export/song_exporter.dart';
import 'export_page.dart';
import 'app_backdrop.dart';
import 'batch_export_page.dart';
import 'breakpoints.dart';
import 'enter_confirms.dart';
import 'share_actions.dart';
import 'settings_sheet.dart';
import 'song_editor_page.dart';
import 'library_page.dart';
import 'song_text_page.dart';
import '../songs/song_library.dart';
import 'tap_along_page.dart';

/// Songs: a list to create, play, duplicate and delete from. On a phone, tapping a
/// song opens its editor; on a wide window the editor sits beside the list.
class SongsPage extends StatefulWidget {
  const SongsPage({
    super.key,
    required this.songs,
    required this.metronome,
    required this.exporter,
    required this.share,
    this.library,
  });

  /// The play-along library; loaded from the app's assets when null (tests pass their own).
  final Future<SongLibrary>? library;
  final ShareActions share;
  final SongExporter exporter;
  final SongsController songs;
  final MetronomeController metronome;

  @override
  State<SongsPage> createState() => _SongsPageState();
}

class _SongsPageState extends State<SongsPage> {
  String? _selectedId;

  SongsController get songs => widget.songs;
  MetronomeController get metronome => widget.metronome;

  void _open(BuildContext context, Song song, {required bool wide}) {
    if (wide) {
      setState(() => _selectedId = song.id);
      return;
    }
    Navigator.of(context).push(
      backdropRoute(
        (_) => SongEditorPage(
          songId: song.id,
          songs: songs,
          metronome: metronome,
          exporter: widget.exporter,
        ),
      ),
    );
  }

  void _exportMany(BuildContext context) {
    Navigator.of(context).push(
      backdropRoute(
        (_) => BatchExportPage(
          songs: songs,
          metronome: metronome,
          exporter: widget.exporter,
        ),
      ),
    );
  }

  /// "New song": a blank one, or one made by typing its structure, or by tapping along to it.
  Future<void> _create(BuildContext context, {required bool wide}) async {
    final choice = await showModalBottomSheet<String>(
      context: context,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      isScrollControlled: true,
      builder: (ctx) => SingleChildScrollView(
        padding: EdgeInsets.only(bottom: 12 + sheetBottomInset(ctx)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                'New song',
                style: Theme.of(ctx).textTheme.titleLarge,
              ),
            ),
            ListTile(
              key: const Key('new-blank'),
              leading: const Icon(Icons.add),
              title: const Text('Blank'),
              subtitle: const Text('Start with one section and build it up'),
              onTap: () => Navigator.pop(ctx, 'blank'),
            ),
            ListTile(
              key: const Key('new-library'),
              leading: const Icon(Icons.library_music_outlined),
              title: const Text('From the library'),
              subtitle: const Text('Metallica, Iron Maiden, Judas Priest and more, ready to play along'),
              onTap: () => Navigator.pop(ctx, 'library'),
            ),
            ListTile(
              key: const Key('new-type'),
              leading: const Icon(Icons.keyboard_outlined),
              title: const Text('Type it'),
              subtitle: const Text(
                'Write the structure as text: Intro 4, Verse 16, Chorus 16',
              ),
              onTap: () => Navigator.pop(ctx, 'type'),
            ),
            ListTile(
              key: const Key('new-tap'),
              leading: const Icon(Icons.touch_app_outlined),
              title: const Text('Tap along'),
              subtitle: const Text(
                "Tap each section as it starts in a song you're listening to",
              ),
              onTap: () => Navigator.pop(ctx, 'tap'),
            ),
          ],
        ),
      ),
    );
    if (choice == null || !context.mounted) return;
    switch (choice) {
      case 'blank':
        _open(context, songs.create(), wide: wide);
      case 'library':
        final pick = await Navigator.of(context)
            .push<LibrarySong>(backdropRoute((_) => LibraryPage(library: widget.library)));
        if (pick != null && context.mounted) {
          final song = pick.toSong(songs.newId());
          songs.importSong(song);
          _open(context, song, wide: wide);
        }
      case 'type':
        final song = await Navigator.of(context)
            .push<Song>(backdropRoute((_) => SongTextPage(songs: songs)));
        if (song != null && context.mounted) _open(context, song, wide: wide);
      case 'tap':
        final song = await Navigator.of(context)
            .push<Song>(backdropRoute((_) => TapAlongPage(songs: songs)));
        if (song != null && context.mounted) _open(context, song, wide: wide);
    }
  }

  void _export(BuildContext context, Song song) {
    Navigator.of(context).push(
      backdropRoute(
        (_) => ExportPage(
          song: song,
          metronome: metronome,
          exporter: widget.exporter,
        ),
      ),
    );
  }

  Future<void> _confirmDelete(BuildContext context, Song song) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => EnterConfirms(
        onConfirm: () => Navigator.pop(ctx, true),
        child: AlertDialog(
        title: const Text('Delete song?'),
        content: Text(
          '"${song.name}" will be removed from this device. This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            autofocus: true, // Enter confirms
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Delete'),
          ),
        ],
      ),
      ),
    );
    if (ok == true) {
      if (metronome.activeSong?.id == song.id) metronome.stop();
      if (_selectedId == song.id) setState(() => _selectedId = null);
      songs.delete(song.id);
    }
  }

  List<Widget> _tiles(BuildContext context, {required bool wide}) => [
    for (final s in songs.songs) ...[
      _SongTile(
        song: s,
        selected: wide && _selectedId == s.id,
        playing: metronome.activeSong?.id == s.id,
        onOpen: () => _open(context, s, wide: wide),
        onPlay: () => metronome.activeSong?.id == s.id
            ? metronome.stop()
            : metronome.playSong(s),
        onDuplicate: () => songs.duplicate(s.id),
        onExport: () => _export(context, s),
        onShare: () => widget.share.shareSong(context, s),
        onDelete: () => _confirmDelete(context, s),
      ),
      const SizedBox(height: 10),
    ],
  ];

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: Listenable.merge([songs, metronome]),
      builder: (context, _) => LayoutBuilder(
        builder: (context, box) {
          // Follows the window, like the side rail does, not the (rail-reduced) content width.
          final wide = MediaQuery.sizeOf(context).width >= twoColumnBreakpoint;
          if (!songs.loaded)
            return const Center(child: CircularProgressIndicator());

          if (wide) {
            if (_selectedId != null && songs.byId(_selectedId!) == null)
              _selectedId = null;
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
                            Expanded(
                              child: Text(
                                'Songs',
                                style: t.textTheme.headlineMedium,
                              ),
                            ),
                            TransferMenu(
                              actions: widget.share,
                              onExportAudio: () => _exportMany(context),
                            ),
                            FilledButton.icon(
                              key: const Key('new-song'),
                              style: FilledButton.styleFrom(
                                minimumSize: const Size(0, 40),
                              ),
                              onPressed: () => _create(context, wide: true),
                              icon: const Icon(Icons.add),
                              label: const Text('New'),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: songs.songs.isEmpty
                            ? Padding(
                                padding: const EdgeInsets.all(24),
                                child: Text(
                                  'No songs yet. Create one to get started.',
                                  style: t.textTheme.bodyMedium?.copyWith(
                                    color: t.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                              )
                            : ListView(
                                padding: const EdgeInsets.fromLTRB(
                                  16,
                                  0,
                                  16,
                                  16,
                                ),
                                children: _tiles(context, wide: true),
                              ),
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
                              Icon(
                                Icons.queue_music,
                                size: 48,
                                color: t.colorScheme.outline,
                              ),
                              const SizedBox(height: 12),
                              Text(
                                'Select a song to edit it',
                                key: const Key('no-selection'),
                                style: t.textTheme.titleMedium,
                              ),
                            ],
                          ),
                        )
                      : SongEditorPage(
                          key: ValueKey('editor-$_selectedId'),
                          songId: _selectedId!,
                          songs: songs,
                          metronome: metronome,
                          exporter: widget.exporter,
                          embedded: true,
                          onDeleted: () => setState(() => _selectedId = null),
                        ),
                ),
              ],
            );
          }

          return Scaffold(
            backgroundColor: Colors.transparent,
            floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
            floatingActionButton: FloatingActionButton.extended(
              key: const Key('new-song'),
              heroTag: null,
              onPressed: () => _create(context, wide: false),
              icon: const Icon(Icons.add),
              label: const Text('New song'),
            ),
            body: songs.songs.isEmpty
                ? Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 560),
                      child: _Empty(
                        onCreate: () => _create(context, wide: false),
                        onImport: () => widget.share.importFile(context),
                      ),
                    ),
                  )
                : centeredColumn(
                    560,
                    const EdgeInsets.fromLTRB(16, 16, 16, 96),
                    (padding) => ListView(
                      padding: padding,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: Text(
                                'Songs',
                                style: t.textTheme.headlineMedium,
                              ),
                            ),
                            TransferMenu(
                              actions: widget.share,
                              onExportAudio: () => _exportMany(context),
                            ),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          'Sections with their own tempo, meter, bars and count-in.',
                          style: t.textTheme.bodyMedium?.copyWith(
                            color: t.colorScheme.onSurfaceVariant,
                          ),
                        ),
                        const SizedBox(height: 16),
                        ..._tiles(context, wide: false),
                      ],
                    ),
                  ),
          );
        },
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.onCreate, required this.onImport});
  final VoidCallback onCreate;
  final VoidCallback onImport;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Center(
      child: SingleChildScrollView(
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
              style: t.textTheme.bodyMedium?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              key: const Key('create-first-song'),
              onPressed: onCreate,
              icon: const Icon(Icons.add),
              label: const Text('Create your first song'),
            ),
            const SizedBox(height: 8),
            TextButton(
              key: const Key('import-empty'),
              onPressed: onImport,
              child: const Text('Import from file…'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SongTile extends StatelessWidget {
  const _SongTile({
    required this.song,
    required this.selected,
    required this.playing,
    required this.onOpen,
    required this.onPlay,
    required this.onDuplicate,
    required this.onExport,
    required this.onShare,
    required this.onDelete,
  });

  final VoidCallback onExport;
  final VoidCallback onShare;
  final Song song;
  final bool selected;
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
        side: BorderSide(
          color: playing || selected ? cs.primary : cs.outlineVariant,
          width: playing || selected ? 1.5 : 1,
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onOpen,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 4, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // title and buttons on one line, so the summary below gets the full width
              Row(
                children: [
                  Expanded(
                    child: Text(
                      song.name.isEmpty ? 'Untitled' : song.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: t.textTheme.titleMedium,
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
                      'share' => onShare(),
                      _ => onDelete(),
                    },
                    itemBuilder: (_) => const [
                      PopupMenuItem(value: 'share', child: Text('Share…')),
                      PopupMenuItem(value: 'exp', child: Text('Export audio…')),
                      PopupMenuItem(value: 'dup', child: Text('Duplicate')),
                      PopupMenuItem(value: 'del', child: Text('Delete')),
                    ],
                  ),
                ],
              ),
              Padding(
                padding: const EdgeInsets.only(right: 12),
                child: Text(
                  song.sections.isEmpty
                      ? song.summary
                      : '${song.summary} · ${formatDuration(song.duration)}',
                  style: t.textTheme.bodySmall?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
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
