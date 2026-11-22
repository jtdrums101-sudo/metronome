import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'playlist.dart';

/// Where playlists live. The app depends only on this interface.
abstract class PlaylistRepository {
  Future<List<Playlist>> load();
  Future<void> save(List<Playlist> playlists);
}

class MemoryPlaylistRepository implements PlaylistRepository {
  MemoryPlaylistRepository([List<Playlist> initial = const []]) : _lists = List.of(initial);
  List<Playlist> _lists;
  int saveCount = 0;

  @override
  Future<List<Playlist>> load() async => List.of(_lists);

  @override
  Future<void> save(List<Playlist> playlists) async {
    _lists = List.of(playlists);
    saveCount++;
  }
}

/// One JSON file next to the songs file, written safely (write, then rename).
class FilePlaylistRepository implements PlaylistRepository {
  FilePlaylistRepository({this.directory});
  final Directory? directory;

  Future<File> _file() async {
    final base = directory ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}metronome');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}playlists.json');
  }

  @override
  Future<List<Playlist>> load() async {
    final file = await _file();
    if (!await file.exists()) return [];
    try {
      final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final out = <Playlist>[];
      for (final raw in (data['playlists'] as List? ?? const [])) {
        try {
          out.add(Playlist.fromJson(raw as Map<String, dynamic>));
        } catch (_) {
          // skip one damaged playlist rather than lose them all
        }
      }
      return out;
    } catch (_) {
      try {
        await file.rename('${file.path}.damaged');
      } catch (_) {}
      return [];
    }
  }

  @override
  Future<void> save(List<Playlist> playlists) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'playlists': [for (final p in playlists) p.toJson()],
    }));
    await tmp.rename(file.path);
  }
}
