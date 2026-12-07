/// The file that carries songs and playlists from one device to another.
library;

import 'dart:convert';
import 'dart:typed_data';

import '../playlists/playlist.dart';
import '../songs/song.dart';
import '../state/playlists_controller.dart';
import '../state/songs_controller.dart';

const shareFormat = 'metronome-share';
const shareVersion = 1;
const shareExtension = 'metro';

/// Files bigger than this are not ours (a few hundred songs fit in well under 1 MB).
const maxShareBytes = 8 * 1024 * 1024;

/// The file could not be read as a MetronomeX file; [message] is fit to show the user.
class ShareFormatException implements Exception {
  const ShareFormatException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ShareBundle {
  const ShareBundle({this.songs = const [], this.playlists = const []});

  final List<Song> songs;
  final List<Playlist> playlists;

  bool get isEmpty => songs.isEmpty && playlists.isEmpty;

  /// One song.
  factory ShareBundle.ofSong(Song s) => ShareBundle(songs: [s]);

  /// A playlist together with every song it uses (each once).
  factory ShareBundle.ofPlaylist(Playlist p, Song? Function(String id) lookup) {
    final seen = <String>{};
    final songs = <Song>[];
    for (final id in p.songIds) {
      final s = lookup(id);
      if (s != null && seen.add(id)) songs.add(s);
    }
    return ShareBundle(songs: songs, playlists: [p]);
  }

  Uint8List toBytes() {
    final data = {
      'format': shareFormat,
      'version': shareVersion,
      'songs': [for (final s in songs) s.toJson()],
      'playlists': [for (final p in playlists) p.toJson()],
    };
    return Uint8List.fromList(utf8.encode(const JsonEncoder.withIndent(' ').convert(data)));
  }

  /// Reads a file. Entries that are damaged are left out; a file that is not ours, is
  /// from a newer version, or has nothing usable in it is refused with a clear message.
  static ShareBundle parse(Uint8List bytes) {
    if (bytes.length > maxShareBytes) {
      throw const ShareFormatException('That file is too big to be a MetronomeX file.');
    }
    final Object? data;
    try {
      data = jsonDecode(utf8.decode(bytes));
    } catch (_) {
      throw const ShareFormatException("That doesn't look like a MetronomeX file.");
    }
    if (data is! Map<String, dynamic> || data['format'] != shareFormat) {
      throw const ShareFormatException("That doesn't look like a MetronomeX file.");
    }
    final v = data['version'];
    if (v is! int || v < 1) {
      throw const ShareFormatException("That doesn't look like a MetronomeX file.");
    }
    if (v > shareVersion) {
      throw const ShareFormatException(
          'That file was made by a newer version of the app. Update this app and try again.');
    }
    final songs = <Song>[];
    final songIds = <String>{};
    for (final j in (data['songs'] is List ? data['songs'] as List : const [])) {
      try {
        final s = Song.fromJson(j as Map<String, dynamic>);
        if (s.id.isNotEmpty && songIds.add(s.id)) songs.add(s);
      } catch (_) {}
    }
    final lists = <Playlist>[];
    final listIds = <String>{};
    for (final j in (data['playlists'] is List ? data['playlists'] as List : const [])) {
      try {
        final p = Playlist.fromJson(j as Map<String, dynamic>);
        if (p.id.isNotEmpty && listIds.add(p.id)) lists.add(p);
      } catch (_) {}
    }
    final b = ShareBundle(songs: songs, playlists: lists);
    if (b.isEmpty) throw const ShareFormatException('There are no songs or playlists in that file.');
    return b;
  }

  /// "Blue Monk.metro", safe to use as a file name on every system.
  static String fileNameFor(String name) {
    final clean = name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '').trim();
    return '${clean.isEmpty ? 'MetronomeX' : clean}.$shareExtension';
  }
}

enum ImportKind {
  /// Not on this device yet.
  added,

  /// Already here and identical: nothing to do.
  same,

  /// Same id but different content (edited on one of the devices).
  conflict,
}

/// What an import would do, worked out before anything is changed.
class ImportPlan {
  const ImportPlan({required this.songs, required this.playlists});
  final Map<String, ImportKind> songs; // by song id
  final Map<String, ImportKind> playlists;

  int _count(Map<String, ImportKind> m, ImportKind k) => m.values.where((x) => x == k).length;
  int get newSongs => _count(songs, ImportKind.added);
  int get sameSongs => _count(songs, ImportKind.same);
  int get conflictingSongs => _count(songs, ImportKind.conflict);
  int get newPlaylists => _count(playlists, ImportKind.added);
  int get samePlaylists => _count(playlists, ImportKind.same);
  int get conflictingPlaylists => _count(playlists, ImportKind.conflict);
  int get conflicts => conflictingSongs + conflictingPlaylists;
  bool get changesAnything => newSongs + newPlaylists + conflicts > 0;
}

/// What to do with items that exist here but differ.
enum ConflictChoice { keepBoth, replace, skip }

class ImportResult {
  const ImportResult({
    this.songsAdded = 0,
    this.playlistsAdded = 0,
    this.replaced = 0,
    this.copied = 0,
    this.skipped = 0,
    this.unchanged = 0,
  });
  final int songsAdded;
  final int playlistsAdded;
  final int replaced;
  final int copied;
  final int skipped;
  final int unchanged;

  /// "Added 2 songs and 1 playlist." and so on, for a message to the user.
  String get summary {
    final parts = <String>[];
    String n(int c, String one) => '$c ${c == 1 ? one : '${one}s'}';
    final added = <String>[
      if (songsAdded > 0) n(songsAdded, 'song'),
      if (playlistsAdded > 0) n(playlistsAdded, 'playlist'),
    ];
    if (added.isNotEmpty) parts.add('Added ${added.join(' and ')}');
    if (replaced > 0) parts.add('replaced ${n(replaced, 'item')}');
    if (copied > 0) parts.add('kept both versions of ${n(copied, 'item')}');
    if (skipped > 0) parts.add('skipped ${n(skipped, 'item')}');
    if (parts.isEmpty) return 'Nothing to import: everything in that file is already here.';
    final s = parts.join(', ');
    return '${s[0].toUpperCase()}${s.substring(1)}.';
  }
}

bool _sameJson(Map<String, dynamic> a, Map<String, dynamic> b) => jsonEncode(a) == jsonEncode(b);

ImportPlan planImport(ShareBundle b, SongsController songs, PlaylistsController playlists) {
  final sm = <String, ImportKind>{};
  for (final s in b.songs) {
    final have = songs.byId(s.id);
    sm[s.id] = have == null
        ? ImportKind.added
        : (_sameJson(have.toJson(), s.toJson()) ? ImportKind.same : ImportKind.conflict);
  }
  final pm = <String, ImportKind>{};
  for (final p in b.playlists) {
    final have = playlists.byId(p.id);
    pm[p.id] = have == null
        ? ImportKind.added
        : (_sameJson(have.toJson(), p.toJson()) ? ImportKind.same : ImportKind.conflict);
  }
  return ImportPlan(songs: sm, playlists: pm);
}

/// Carries out an import. Nothing is ever deleted; items that are not in conflict are
/// simply added, and [choice] decides what happens to the ones that are.
ImportResult applyImport(
  ShareBundle b,
  SongsController songs,
  PlaylistsController playlists,
  ConflictChoice choice,
) {
  final plan = planImport(b, songs, playlists);
  var songsAdded = 0, playlistsAdded = 0, replaced = 0, copied = 0, skipped = 0, unchanged = 0;

  // Songs first, so playlists can point at them. [idMap] says which local song an
  // imported song id stands for (a kept-both copy gets a fresh id).
  final idMap = <String, String>{};
  for (final s in b.songs) {
    switch (plan.songs[s.id]!) {
      case ImportKind.added:
        songs.importSong(s);
        idMap[s.id] = s.id;
        songsAdded++;
      case ImportKind.same:
        idMap[s.id] = s.id;
        unchanged++;
      case ImportKind.conflict:
        switch (choice) {
          case ConflictChoice.replace:
            songs.importSong(s);
            idMap[s.id] = s.id;
            replaced++;
          case ConflictChoice.keepBoth:
            final id = songs.newId();
            songs.importSong(Song(id: id, name: '${s.name} (imported)', sections: s.sections, loop: s.loop));
            idMap[s.id] = id;
            copied++;
          case ConflictChoice.skip:
            idMap[s.id] = s.id; // playlists keep using the local version
            skipped++;
        }
    }
  }

  Playlist remapped(Playlist p, {String? id, String? name}) => Playlist(
        id: id ?? p.id,
        name: name ?? p.name,
        songIds: [for (final sid in p.songIds) idMap[sid] ?? sid],
        pauseSeconds: p.pauseSeconds,
        autoAdvance: p.autoAdvance,
      );

  for (final p in b.playlists) {
    switch (plan.playlists[p.id]!) {
      case ImportKind.added:
        playlists.importPlaylist(remapped(p));
        playlistsAdded++;
      case ImportKind.same:
        unchanged++;
      case ImportKind.conflict:
        switch (choice) {
          case ConflictChoice.replace:
            playlists.importPlaylist(remapped(p));
            replaced++;
          case ConflictChoice.keepBoth:
            playlists.importPlaylist(remapped(p, id: playlists.newId(), name: '${p.name} (imported)'));
            copied++;
          case ConflictChoice.skip:
            skipped++;
        }
    }
  }
  return ImportResult(
    songsAdded: songsAdded,
    playlistsAdded: playlistsAdded,
    replaced: replaced,
    copied: copied,
    skipped: skipped,
    unchanged: unchanged,
  );
}
