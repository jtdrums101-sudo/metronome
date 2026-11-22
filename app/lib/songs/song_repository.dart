import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'song.dart';

/// Where songs live. The app depends only on this interface.
abstract class SongRepository {
  Future<List<Song>> load();
  Future<void> save(List<Song> songs);
}

/// Keeps songs in memory (tests, previews).
class MemorySongRepository implements SongRepository {
  MemorySongRepository([List<Song> initial = const []]) : _songs = List.of(initial);
  List<Song> _songs;
  int saveCount = 0;

  @override
  Future<List<Song>> load() async => List.of(_songs);

  @override
  Future<void> save(List<Song> songs) async {
    _songs = List.of(songs);
    saveCount++;
  }
}

/// Stores all songs in one JSON file on the device.
class FileSongRepository implements SongRepository {
  FileSongRepository({this.directory});

  /// Override for tests; defaults to the app's documents folder.
  final Directory? directory;

  Future<File> _file() async {
    final base = directory ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}metronome');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}songs.json');
  }

  @override
  Future<List<Song>> load() async {
    final file = await _file();
    if (!await file.exists()) return [];
    try {
      final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final songs = <Song>[];
      for (final raw in (data['songs'] as List? ?? const [])) {
        try {
          songs.add(Song.fromJson(raw as Map<String, dynamic>));
        } catch (_) {
          // skip one damaged song rather than losing everything
        }
      }
      return songs;
    } catch (_) {
      // Unreadable file: keep a copy so nothing is silently destroyed, start empty.
      try {
        await file.rename('${file.path}.damaged');
      } catch (_) {}
      return [];
    }
  }

  @override
  Future<void> save(List<Song> songs) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'songs': [for (final s in songs) s.toJson()],
    }));
    await tmp.rename(file.path); // write-then-rename: a crash never leaves half a file
  }
}
