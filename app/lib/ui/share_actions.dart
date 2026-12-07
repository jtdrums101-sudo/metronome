import 'package:flutter/material.dart';

import 'enter_confirms.dart';

import '../playlists/playlist.dart';
import '../share/share_bundle.dart';
import '../share/share_transport.dart';
import '../songs/song.dart';
import '../state/playlists_controller.dart';
import '../state/songs_controller.dart';

/// Sharing songs and playlists between devices as a small `.metro` file, and
/// importing one. Used by the Songs and Playlists screens.
class ShareActions {
  ShareActions({required this.songs, required this.playlists, required this.transport});
  final SongsController songs;
  final PlaylistsController playlists;
  final ShareTransport transport;

  void _say(BuildContext context, String text) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text)));
  }

  Future<void> _send(BuildContext context, ShareBundle bundle, String name, String title) async {
    try {
      final done = await transport.send(
        fileName: ShareBundle.fileNameFor(name),
        bytes: bundle.toBytes(),
        title: title,
      );
      if (done != null) _say(context, done);
    } catch (e) {
      _say(context, 'Could not share: $e');
    }
  }

  Future<void> shareSong(BuildContext context, Song song) =>
      _send(context, ShareBundle.ofSong(song), song.name, 'Share song');

  Future<void> sharePlaylist(BuildContext context, Playlist p) =>
      _send(context, ShareBundle.ofPlaylist(p, songs.byId), p.name, 'Share playlist');

  Future<void> shareAll(BuildContext context) {
    final b = ShareBundle(songs: songs.songs, playlists: playlists.playlists);
    if (b.isEmpty) {
      _say(context, 'There is nothing to share yet.');
      return Future.value();
    }
    final d = DateTime.now();
    String two(int v) => v.toString().padLeft(2, '0');
    return _send(context, b, 'Metronomex ${d.year}-${two(d.month)}-${two(d.day)}', 'Share everything');
  }

  Future<void> importFile(BuildContext context) async {
    final PickedFile? file;
    try {
      file = await transport.pick();
    } catch (e) {
      _say(context, 'Could not open the file: $e');
      return;
    }
    if (file == null || !context.mounted) return;
    final ShareBundle bundle;
    try {
      bundle = ShareBundle.parse(file.bytes);
    } on ShareFormatException catch (e) {
      _say(context, e.message);
      return;
    }
    final plan = planImport(bundle, songs, playlists);
    if (!plan.changesAnything) {
      _say(context, const ImportResult().summary);
      return;
    }
    final choice = await showDialog<ConflictChoice>(
      context: context,
      builder: (_) => _ImportDialog(plan: plan, fileName: file!.name),
    );
    if (choice == null) return;
    final result = applyImport(bundle, songs, playlists, choice);
    _say(context, result.summary);
  }
}

class _ImportDialog extends StatefulWidget {
  const _ImportDialog({required this.plan, required this.fileName});
  final ImportPlan plan;
  final String fileName;

  @override
  State<_ImportDialog> createState() => _ImportDialogState();
}

class _ImportDialogState extends State<_ImportDialog> {
  ConflictChoice _choice = ConflictChoice.keepBoth;

  static const _explain = {
    ConflictChoice.keepBoth: 'Your version stays; the imported one is added as "(imported)".',
    ConflictChoice.replace: 'The imported version takes the place of yours.',
    ConflictChoice.skip: 'Leave yours as it is and do not import these.',
  };

  String _line(int n, String one) => '$n ${n == 1 ? one : '${one}s'}';

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final p = widget.plan;
    final lines = <String>[
      if (p.newSongs > 0) _line(p.newSongs, 'new song'),
      if (p.newPlaylists > 0) _line(p.newPlaylists, 'new playlist'),
      if (p.sameSongs + p.samePlaylists > 0)
        '${p.sameSongs + p.samePlaylists} already here, identical (nothing to do)',
    ];
    return EnterConfirms(
      onConfirm: () => Navigator.pop(context, _choice),
      child: AlertDialog(
      key: const Key('import-dialog'),
      title: const Text('Import from file'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(widget.fileName,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 12),
            for (final l in lines) Padding(padding: const EdgeInsets.only(bottom: 4), child: Text(l)),
            if (p.conflicts > 0) ...[
              const SizedBox(height: 12),
              Text(
                '${p.conflicts} ${p.conflicts == 1 ? 'item exists' : 'items exist'} here but '
                '${p.conflicts == 1 ? 'differs' : 'differ'} from the file. What should happen to '
                '${p.conflicts == 1 ? 'it' : 'them'}?',
              ),
              const SizedBox(height: 10),
              SegmentedButton<ConflictChoice>(
                key: const Key('conflict-choice'),
                showSelectedIcon: false,
                style: SegmentedButton.styleFrom(
                    padding: const EdgeInsets.symmetric(horizontal: 6)),
                segments: const [
                  ButtonSegment(value: ConflictChoice.keepBoth, label: _OneLine('Keep both')),
                  ButtonSegment(value: ConflictChoice.replace, label: _OneLine('Replace')),
                  ButtonSegment(value: ConflictChoice.skip, label: _OneLine('Skip')),
                ],
                selected: {_choice},
                onSelectionChanged: (s) => setState(() => _choice = s.first),
              ),
              const SizedBox(height: 8),
              Text(_explain[_choice]!,
                  style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          key: const Key('import-confirm'),
          autofocus: true, // Enter confirms
          onPressed: () => Navigator.pop(context, _choice),
          child: const Text('Import'),
        ),
      ],
    ),
    );
  }
}

/// A label that shrinks a little rather than wrapping.
class _OneLine extends StatelessWidget {
  const _OneLine(this.text);
  final String text;
  @override
  Widget build(BuildContext context) =>
      FittedBox(fit: BoxFit.scaleDown, child: Text(text, maxLines: 1, softWrap: false));
}

/// The ⋮ menu on the Songs and Playlists headers.
class TransferMenu extends StatelessWidget {
  const TransferMenu({super.key, required this.actions, this.onExportAudio});
  final ShareActions actions;

  /// Opens the page that exports several songs as audio files at once.
  final VoidCallback? onExportAudio;

  @override
  Widget build(BuildContext context) {
    return PopupMenuButton<String>(
      key: const Key('transfer-menu'),
      tooltip: 'Import and share',
      onSelected: (v) {
        if (v == 'import') actions.importFile(context);
        if (v == 'all') actions.shareAll(context);
        if (v == 'export') onExportAudio?.call();
      },
      itemBuilder: (_) => [
        const PopupMenuItem(value: 'import', child: Text('Import from file…')),
        const PopupMenuItem(value: 'all', child: Text('Share everything…')),
        if (onExportAudio != null)
          const PopupMenuItem(value: 'export', child: Text('Export songs as audio…')),
      ],
    );
  }
}
