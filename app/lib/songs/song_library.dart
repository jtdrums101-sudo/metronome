/// The built-in play-along library: well-known songs with their tempo and a generic layout
/// (intro, verses, choruses, solo, outro) filled with the app's own grooves.
///
/// This is not a transcription of anyone's drumming or tab; it is facts (tempo, length) plus a
/// starting layout to edit. See tools/make_library.py.
library;

import 'dart:convert';

import 'package:flutter/services.dart' show rootBundle;

import 'song.dart';

class LibrarySong {
  const LibrarySong({
    required this.id,
    required this.artist,
    required this.title,
    required this.bpm,
    required this.length,
    required this.tempoNote,
    required this.sections,
  });

  final String id;
  final String artist;
  final String title;
  final int bpm;

  /// Studio running time, "m:ss".
  final String length;

  /// Where the tempo came from and what else the sources said.
  final String tempoNote;
  final List<SongSection> sections;

  int get bars => sections.fold(0, (n, s) => n + s.bars);

  /// A copy for the user's own song list: new id, one count-in bar, editable like any song.
  Song toSong(String newId) => Song(
        id: newId,
        name: '$artist - $title',
        sections: [
          for (var i = 0; i < sections.length; i++)
            i == 0 ? _withCountIn(sections[i]) : sections[i],
        ],
      );

  static SongSection _withCountIn(SongSection s) => SongSection(
        name: s.name,
        bars: s.bars,
        bpmStart: s.bpmStart,
        groove: s.groove,
        fill: s.fill,
        countInBars: 1,
      );

  static LibrarySong? fromJson(Object? json) {
    if (json is! Map) return null;
    final bpm = json['bpm'];
    final secs = json['sections'];
    if (json['id'] is! String || json['title'] is! String || bpm is! num || secs is! List) {
      return null;
    }
    final sections = <SongSection>[];
    for (final s in secs) {
      if (s is! Map || s['bars'] is! num) return null;
      sections.add(SongSection(
        name: (s['name'] as String?) ?? '',
        bars: (s['bars'] as num).toInt().clamp(1, maxBars),
        bpmStart: bpm.toDouble(),
        groove: s['groove'] as String?,
        fill: s['fill'] as String?,
      ));
    }
    if (sections.isEmpty) return null;
    return LibrarySong(
      id: json['id'] as String,
      artist: (json['artist'] as String?) ?? '',
      title: json['title'] as String,
      bpm: bpm.toInt(),
      length: (json['length'] as String?) ?? '',
      tempoNote: (json['tempoNote'] as String?) ?? '',
      sections: sections,
    );
  }
}

class SongLibrary {
  const SongLibrary(this.songs);

  final List<LibrarySong> songs;

  static const assetPath = 'assets/library/songs.json';

  static SongLibrary parse(String text) {
    final root = jsonDecode(text);
    final list = root is Map ? root['songs'] : null;
    if (list is! List) return const SongLibrary([]);
    return SongLibrary([
      for (final j in list)
        if (LibrarySong.fromJson(j) case final s?) s,
    ]);
  }

  static Future<SongLibrary> load() async => parse(await rootBundle.loadString(assetPath));

  List<String> get artists => {for (final s in songs) s.artist}.toList();

  /// Songs matching [query] in the artist or title.
  List<LibrarySong> search(String query) {
    final q = query.trim().toLowerCase();
    if (q.isEmpty) return songs;
    return [
      for (final s in songs)
        if ('${s.artist} ${s.title}'.toLowerCase().contains(q)) s,
    ];
  }
}
