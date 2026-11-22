import 'package:flutter/foundation.dart';

import '../playlists/playlist.dart';
import '../playlists/playlist_repository.dart';
import 'songs_controller.dart';

/// The playlists: create, edit, reorder; saved after every change. Songs that get
/// deleted disappear from every playlist.
class PlaylistsController extends ChangeNotifier {
  PlaylistsController(this.songs, this.repository) {
    songs.addListener(_prune);
  }

  final SongsController songs;
  final PlaylistRepository repository;
  List<Playlist> _lists = [];
  bool _loaded = false;
  int _idCounter = 0;
  Future<void> _saving = Future.value();

  List<Playlist> get playlists => List.unmodifiable(_lists);
  bool get loaded => _loaded;

  Playlist? byId(String id) {
    for (final p in _lists) {
      if (p.id == id) return p;
    }
    return null;
  }

  Future<void> load() async {
    _lists = await repository.load();
    _loaded = true;
    notifyListeners();
    _prune();
  }

  String newId() => 'pl-${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_idCounter++}';

  Playlist create({String name = 'New playlist'}) {
    final p = Playlist(id: newId(), name: name);
    _lists = [..._lists, p];
    _changed();
    return p;
  }

  /// Adds [p] with its own id, or replaces the playlist that has that id (an import).
  void importPlaylist(Playlist p) {
    final i = _lists.indexWhere((x) => x.id == p.id);
    _lists = i < 0 ? [..._lists, p] : ([..._lists]..[i] = p);
    _changed();
  }

  void update(Playlist p) {
    final i = _lists.indexWhere((x) => x.id == p.id);
    if (i < 0) return;
    _lists = [..._lists]..[i] = p;
    _changed();
  }

  Playlist? duplicate(String id) {
    final src = byId(id);
    if (src == null) return null;
    final copy = Playlist(
      id: newId(),
      name: '${src.name} copy',
      songIds: src.songIds,
      pauseSeconds: src.pauseSeconds,
      autoAdvance: src.autoAdvance,
    );
    final i = _lists.indexWhere((x) => x.id == id);
    _lists = [..._lists]..insert(i + 1, copy);
    _changed();
    return copy;
  }

  void delete(String id) {
    _lists = _lists.where((p) => p.id != id).toList();
    _changed();
  }

  void addSong(String playlistId, String songId) {
    final p = byId(playlistId);
    if (p == null || songs.byId(songId) == null) return;
    update(p.copyWith(songIds: [...p.songIds, songId]));
  }

  void removeAt(String playlistId, int index) {
    final p = byId(playlistId);
    if (p == null || index < 0 || index >= p.songIds.length) return;
    update(p.copyWith(songIds: [...p.songIds]..removeAt(index)));
  }

  void reorder(String playlistId, int oldIndex, int newIndex) {
    final p = byId(playlistId);
    if (p == null) return;
    if (newIndex > oldIndex) newIndex -= 1;
    final ids = [...p.songIds];
    ids.insert(newIndex, ids.removeAt(oldIndex));
    update(p.copyWith(songIds: ids));
  }

  /// Drops entries whose song no longer exists.
  void _prune() {
    if (!songs.loaded || !_loaded) return;
    var changed = false;
    final next = <Playlist>[];
    for (final p in _lists) {
      final kept = [for (final id in p.songIds) if (songs.byId(id) != null) id];
      if (kept.length != p.songIds.length) {
        changed = true;
        next.add(p.copyWith(songIds: kept));
      } else {
        next.add(p);
      }
    }
    if (changed) {
      _lists = next;
      _changed();
    }
  }

  void _changed() {
    notifyListeners();
    final snapshot = List<Playlist>.of(_lists);
    _saving = _saving.then((_) => repository.save(snapshot)).catchError((Object e) {
      debugPrint('Saving playlists failed: $e');
    });
  }

  Future<void> flush() => _saving;

  @override
  void dispose() {
    songs.removeListener(_prune);
    super.dispose();
  }
}
