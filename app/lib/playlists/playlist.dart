/// A setlist: songs in order, played one after another.
library;

import '../songs/song.dart';

const maxPauseSeconds = 60;

class Playlist {
  const Playlist({
    required this.id,
    this.name = 'New playlist',
    this.songIds = const [],
    this.pauseSeconds = 4,
    this.autoAdvance = true,
  });

  final String id;
  final String name;

  /// Songs by id (the same song may appear more than once).
  final List<String> songIds;

  /// Silence between one song ending and the next starting (0 to 60).
  final int pauseSeconds;

  /// Start the next song by itself; otherwise wait for "Next".
  final bool autoAdvance;

  Playlist copyWith({
    String? name,
    List<String>? songIds,
    int? pauseSeconds,
    bool? autoAdvance,
  }) =>
      Playlist(
        id: id,
        name: name ?? this.name,
        songIds: songIds ?? this.songIds,
        pauseSeconds: (pauseSeconds ?? this.pauseSeconds).clamp(0, maxPauseSeconds),
        autoAdvance: autoAdvance ?? this.autoAdvance,
      );

  /// The songs that still exist, in order.
  List<Song> resolve(Song? Function(String id) lookup) =>
      [for (final id in songIds) ?lookup(id)];

  /// Total length: every song plus the pauses between them.
  Duration totalDuration(Song? Function(String id) lookup) {
    final songs = resolve(lookup);
    if (songs.isEmpty) return Duration.zero;
    final pauses = autoAdvance ? pauseSeconds * (songs.length - 1) : 0;
    return songs.fold(Duration(seconds: pauses), (a, s) => a + s.duration);
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'songIds': songIds,
        'pauseSeconds': pauseSeconds,
        'autoAdvance': autoAdvance,
      };

  factory Playlist.fromJson(Map<String, dynamic> j) => Playlist(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? 'Untitled',
        songIds: [for (final s in (j['songIds'] as List? ?? const [])) if (s is String) s],
        autoAdvance: (j['autoAdvance'] as bool?) ?? true,
      ).copyWith(pauseSeconds: (j['pauseSeconds'] is num) ? (j['pauseSeconds'] as num).toInt() : 4);
}
