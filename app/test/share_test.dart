import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/playlists/playlist.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/share/share_bundle.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/playlists_controller.dart';
import 'package:metronome_app/state/songs_controller.dart';

const a = Song(id: 'a', name: 'Alpha', sections: [SongSection(name: 'Verse', bars: 4, bpmStart: 100)]);
const b = Song(id: 'b', name: 'Bravo', loop: true, sections: [
  SongSection(name: 'Intro', bars: 2, bpmStart: 90, countInBars: 1, num: 7, den: 8, groups: [2, 2, 3]),
  SongSection(name: 'Ramp', bars: 8, bpmStart: 90, bpmEnd: 140),
]);
const list = Playlist(id: 'p', name: 'Gig', songIds: ['a', 'b', 'a'], pauseSeconds: 9, autoAdvance: false);

Uint8List bytesOf(Object data) => Uint8List.fromList(utf8.encode(jsonEncode(data)));

Future<(SongsController, PlaylistsController)> device([
  List<Song> songs = const [],
  List<Playlist> lists = const [],
]) async {
  final s = SongsController(MemorySongRepository(songs));
  await s.load();
  final p = PlaylistsController(s, MemoryPlaylistRepository(lists));
  await p.load();
  addTearDown(() {
    p.dispose();
    s.dispose();
  });
  return (s, p);
}

void main() {
  group('file format', () {
    test('songs and playlists survive a round trip exactly', () {
      final out = ShareBundle.parse(const ShareBundle(songs: [a, b], playlists: [list]).toBytes());
      expect(out.songs.map((s) => jsonEncode(s.toJson())), [jsonEncode(a.toJson()), jsonEncode(b.toJson())]);
      expect(jsonEncode(out.playlists.single.toJson()), jsonEncode(list.toJson()));
      expect(out.songs[1].sections[0].groups, [2, 2, 3]);
      expect(out.songs[1].sections[1].bpmEnd, 140);
    });

    test('a playlist is shared with every song it uses, each once', () {
      final bundle = ShareBundle.ofPlaylist(list, (id) => {'a': a, 'b': b}[id]);
      expect(bundle.songs.map((s) => s.id), ['a', 'b']);
      expect(bundle.playlists.single.id, 'p');
    });

    test('a playlist skips songs that no longer exist', () {
      final bundle = ShareBundle.ofPlaylist(list, (id) => id == 'a' ? a : null);
      expect(bundle.songs.map((s) => s.id), ['a']);
    });

    test('file names are safe on every system', () {
      expect(ShareBundle.fileNameFor('Blue Monk'), 'Blue Monk.metro');
      expect(ShareBundle.fileNameFor('AC/DC: Live?'), 'ACDC Live.metro');
      expect(ShareBundle.fileNameFor('  '), 'Metronomex.metro');
      expect(ShareBundle.fileNameFor('a\\b*c"d<e>f|g'), 'abcdefg.metro');
    });

    test('files that are not ours are refused with a clear message', () {
      for (final bad in [
        Uint8List.fromList([1, 2, 3, 255, 254]),
        Uint8List.fromList(utf8.encode('hello')),
        bytesOf([1, 2]),
        bytesOf({'format': 'something-else', 'version': 1, 'songs': []}),
        bytesOf({'format': shareFormat, 'songs': []}),
      ]) {
        expect(() => ShareBundle.parse(bad), throwsA(isA<ShareFormatException>().having(
            (e) => e.message, 'message', contains("doesn't look like a Metronomex file"))));
      }
    });

    test('a file from a newer version says so', () {
      expect(
          () => ShareBundle.parse(bytesOf({'format': shareFormat, 'version': 99, 'songs': [a.toJson()]})),
          throwsA(isA<ShareFormatException>().having((e) => e.message, 'message', contains('newer version'))));
    });

    test('an empty file and huge files are refused', () {
      expect(() => ShareBundle.parse(bytesOf({'format': shareFormat, 'version': 1})),
          throwsA(isA<ShareFormatException>()));
      expect(() => ShareBundle.parse(Uint8List(maxShareBytes + 1)), throwsA(isA<ShareFormatException>()));
    });

    test('damaged entries are left out, the rest is kept', () {
      final out = ShareBundle.parse(bytesOf({
        'format': shareFormat,
        'version': 1,
        'songs': [a.toJson(), 'junk', {'name': 'no id'}, {'id': '', 'name': 'blank id'}, a.toJson()],
        'playlists': [list.toJson(), 7, {'id': 'x', 'songIds': 'nope'}],
      }));
      expect(out.songs.map((s) => s.id), ['a'], reason: 'junk and duplicates dropped');
      expect(out.playlists.map((p) => p.id), ['p'], reason: 'the unreadable playlist is dropped');
    });

    test('out-of-range values are clamped, not trusted', () {
      final out = ShareBundle.parse(bytesOf({
        'format': shareFormat,
        'version': 1,
        'songs': [],
        'playlists': [{'id': 'p', 'pauseSeconds': 99999, 'songIds': []}],
      }));
      expect(out.playlists.single.pauseSeconds, maxPauseSeconds);
    });
  });

  group('import plan', () {
    test('new, identical and conflicting items are told apart', () async {
      final (s, p) = await device([a, b.copyWith(name: 'Bravo edited')], [list]);
      final plan = planImport(const ShareBundle(songs: [a, b, Song(id: 'c', name: 'C')], playlists: [list]), s, p);
      expect(plan.songs, {'a': ImportKind.same, 'b': ImportKind.conflict, 'c': ImportKind.added});
      expect(plan.playlists, {'p': ImportKind.same});
      expect(plan.newSongs, 1);
      expect(plan.conflicts, 1);
      expect(plan.changesAnything, isTrue);
    });

    test('importing what is already here changes nothing', () async {
      final (s, p) = await device([a, b], [list]);
      final plan = planImport(const ShareBundle(songs: [a, b], playlists: [list]), s, p);
      expect(plan.changesAnything, isFalse);
    });
  });

  group('applying an import', () {
    test('onto an empty device: everything arrives, playlists point at their songs', () async {
      final (s, p) = await device();
      final r = applyImport(const ShareBundle(songs: [a, b], playlists: [list]), s, p, ConflictChoice.keepBoth);
      expect(s.songs.map((x) => x.id), ['a', 'b']);
      expect(p.playlists.single.songIds, ['a', 'b', 'a']);
      expect(p.playlists.single.pauseSeconds, 9);
      expect(r.songsAdded, 2);
      expect(r.playlistsAdded, 1);
      expect(r.summary, 'Added 2 songs and 1 playlist.');
    });

    test('nothing already on the device is touched when there is no conflict', () async {
      final (s, p) = await device([const Song(id: 'z', name: 'Mine')], [const Playlist(id: 'q', name: 'My list')]);
      applyImport(const ShareBundle(songs: [a], playlists: [list]), s, p, ConflictChoice.replace);
      expect(s.songs.map((x) => x.id), containsAll(['z', 'a']));
      expect(p.playlists.map((x) => x.id), containsAll(['q', 'p']));
    });

    test('keep both: the imported copy gets a new id and name, playlists use it', () async {
      final edited = a.copyWith(name: 'Alpha (mine)');
      final (s, p) = await device([edited]);
      final r = applyImport(
          const ShareBundle(songs: [a], playlists: [Playlist(id: 'p', name: 'Gig', songIds: ['a'])]),
          s,
          p,
          ConflictChoice.keepBoth);
      expect(s.songs.length, 2);
      expect(s.byId('a')!.name, 'Alpha (mine)', reason: 'mine is untouched');
      final copy = s.songs.firstWhere((x) => x.id != 'a');
      expect(copy.name, 'Alpha (imported)');
      expect(copy.sections.single.bpmStart, 100);
      expect(p.playlists.single.songIds, [copy.id], reason: 'the imported playlist uses the imported song');
      expect(r.copied, 1);
      expect(r.summary, contains('kept both versions of 1 item'));
    });

    test('replace: the imported version wins, same id', () async {
      final (s, p) = await device([a.copyWith(name: 'Old name')]);
      final r = applyImport(const ShareBundle(songs: [a]), s, p, ConflictChoice.replace);
      expect(s.songs.single.name, 'Alpha');
      expect(r.replaced, 1);
    });

    test('skip: mine stays and imported playlists use my version', () async {
      final (s, p) = await device([a.copyWith(name: 'Mine')]);
      final r = applyImport(
          const ShareBundle(songs: [a], playlists: [Playlist(id: 'p', name: 'Gig', songIds: ['a'])]),
          s,
          p,
          ConflictChoice.skip);
      expect(s.songs.single.name, 'Mine');
      expect(p.playlists.single.songIds, ['a']);
      expect(r.skipped, 1);
    });

    test('a conflicting playlist is replaced, kept both, or skipped', () async {
      final mine = list.copyWith(name: 'My Gig');
      for (final c in ConflictChoice.values) {
        final (s, p) = await device([a, b], [mine]);
        applyImport(const ShareBundle(songs: [a, b], playlists: [list]), s, p, c);
        switch (c) {
          case ConflictChoice.replace:
            expect(p.playlists.map((x) => x.name), ['Gig']);
          case ConflictChoice.keepBoth:
            expect(p.playlists.map((x) => x.name), ['My Gig', 'Gig (imported)']);
            expect(p.playlists.map((x) => x.id).toSet().length, 2);
          case ConflictChoice.skip:
            expect(p.playlists.map((x) => x.name), ['My Gig']);
        }
      }
    });

    test('importing twice does not duplicate anything', () async {
      final (s, p) = await device();
      const bundle = ShareBundle(songs: [a, b], playlists: [list]);
      applyImport(bundle, s, p, ConflictChoice.keepBoth);
      final r = applyImport(bundle, s, p, ConflictChoice.keepBoth);
      expect(s.songs.length, 2);
      expect(p.playlists.length, 1);
      expect(r.summary, startsWith('Nothing to import'));
    });

    test('imported data is saved', () async {
      final songRepo = MemorySongRepository();
      final s = SongsController(songRepo);
      await s.load();
      final plRepo = MemoryPlaylistRepository();
      final p = PlaylistsController(s, plRepo);
      await p.load();
      applyImport(const ShareBundle(songs: [a], playlists: [Playlist(id: 'p', name: 'Gig', songIds: ['a'])]),
          s, p, ConflictChoice.keepBoth);
      await s.flush();
      await p.flush();
      expect((await songRepo.load()).single.id, 'a');
      expect((await plRepo.load()).single.songIds, ['a']);
      p.dispose();
      s.dispose();
    });
  });
}
