import 'package:flutter/foundation.dart';

import '../songs/song.dart';
import '../songs/song_repository.dart';

/// The song collection: add, edit, duplicate, delete, saved after every change.
class SongsController extends ChangeNotifier {
  SongsController(this.repository);

  final SongRepository repository;
  List<Song> _songs = [];
  bool _loaded = false;
  int _idCounter = 0;
  Future<void> _saving = Future.value();

  List<Song> get songs => List.unmodifiable(_songs);
  bool get loaded => _loaded;

  Song? byId(String id) {
    for (final s in _songs) {
      if (s.id == id) return s;
    }
    return null;
  }

  Future<void> load() async {
    _songs = await repository.load();
    _loaded = true;
    notifyListeners();
  }

  String newId() =>
      '${DateTime.now().microsecondsSinceEpoch.toRadixString(36)}-${_idCounter++}';

  /// Creates a song with one sensible starting section and returns it.
  Song create({String name = 'New song'}) {
    final song = Song(
      id: newId(),
      name: name,
      sections: const [SongSection(name: 'Intro', bars: 8, countInBars: 1)],
    );
    _songs = [..._songs, song];
    _changed();
    return song;
  }

  /// Adds [song] with its own id, or replaces the song that has that id (an import).
  void importSong(Song song) {
    final i = _songs.indexWhere((s) => s.id == song.id);
    _songs = i < 0 ? [..._songs, song] : ([..._songs]..[i] = song);
    _changed();
  }

  void update(Song song) {
    final i = _songs.indexWhere((s) => s.id == song.id);
    if (i < 0) return;
    _songs = [..._songs]..[i] = song;
    _changed();
  }

  Song? duplicate(String id) {
    final src = byId(id);
    if (src == null) return null;
    final copy = Song(
      id: newId(),
      name: '${src.name} copy',
      sections: src.sections,
      loop: src.loop,
    );
    final i = _songs.indexWhere((s) => s.id == id);
    _songs = [..._songs]..insert(i + 1, copy);
    _changed();
    return copy;
  }

  void delete(String id) {
    _songs = _songs.where((s) => s.id != id).toList();
    _changed();
  }

  void _changed() {
    notifyListeners();
    // Saves are chained so they can never overlap or arrive out of order.
    final snapshot = List<Song>.of(_songs);
    _saving = _saving.then((_) => repository.save(snapshot)).catchError((Object e) {
      debugPrint('Saving songs failed: $e');
    });
  }

  /// Completes when every pending save has finished (used by tests and on exit).
  Future<void> flush() => _saving;
}
