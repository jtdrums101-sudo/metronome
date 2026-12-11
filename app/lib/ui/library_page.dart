import 'package:flutter/material.dart';

import '../songs/song_library.dart';
import 'select_all_on_focus.dart';

/// Pick a song from the play-along library; pops with a [LibrarySong].
class LibraryPage extends StatefulWidget {
  const LibraryPage({super.key, this.library});

  /// Loaded from the app's assets when null.
  final Future<SongLibrary>? library;

  @override
  State<LibraryPage> createState() => _LibraryPageState();
}

class _LibraryPageState extends State<LibraryPage> {
  late final Future<SongLibrary> _future = widget.library ?? SongLibrary.load();
  String _query = '';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Play-along library')),
      body: FutureBuilder<SongLibrary>(
        future: _future,
        builder: (context, snap) {
          if (snap.hasError) {
            return const Center(child: Text("Couldn't load the library"));
          }
          final lib = snap.data;
          if (lib == null) return const Center(child: CircularProgressIndicator());
          final shown = lib.search(_query);
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
                children: [
                  Card(
                    key: const Key('library-note'),
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(
                        'Tempo and length are real; the layout and drum parts are an '
                        'approximation made from the app\'s own grooves, not a transcription. '
                        'Add a song, then adjust the sections and grooves to match the record.',
                        style: t.textTheme.bodyMedium,
                      ),
                    ),
                  ),
                  const SizedBox(height: 8),
                  SelectAllOnFocus(
                    child: TextField(
                    key: const Key('library-search'),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'Search artist or song',
                      border: OutlineInputBorder(),
                    ),
                    onChanged: (v) => setState(() => _query = v),
                  )),
                  if (shown.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: Text('Nothing matches')),
                    ),
                  for (final artist in lib.artists)
                    ..._group(context, artist, [
                      for (final s in shown)
                        if (s.artist == artist) s,
                    ]),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  List<Widget> _group(BuildContext context, String artist, List<LibrarySong> songs) {
    if (songs.isEmpty) return const [];
    final t = Theme.of(context);
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 16, 4, 4),
        child: Text(artist, style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.primary)),
      ),
      for (final s in songs)
        ListTile(
          key: Key('lib-${s.id}'),
          title: Text(s.title),
          subtitle: Text('${s.bpm} BPM · ${s.length} · ${s.bars} bars'),
          trailing: const Icon(Icons.add_circle_outline),
          onTap: () => _confirm(context, s),
        ),
    ];
  }

  Future<void> _confirm(BuildContext context, LibrarySong s) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(s.title),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('${s.artist} · ${s.bpm} BPM · ${s.length}'),
              const SizedBox(height: 8),
              Text(s.tempoNote),
              const SizedBox(height: 12),
              for (final sec in s.sections) Text('${sec.name}  ·  ${sec.bars} bars'),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            key: const Key('library-add'),
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Add to my songs'),
          ),
        ],
      ),
    );
    if (ok == true && context.mounted) Navigator.pop(context, s);
  }
}
