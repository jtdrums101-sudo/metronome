import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/platform/playback_keeper.dart';
import 'package:metronome_app/playlists/playlist.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/metronome_controller.dart';
import 'package:metronome_app/state/playlist_runner.dart';
import 'package:metronome_app/state/playlists_controller.dart';
import 'package:metronome_app/state/songs_controller.dart';

import 'controller_test.dart' show testLibrary;

// 1 bar of 4/4 at 120 = 2 s
const a = Song(id: 'a', name: 'A', sections: [SongSection(bars: 1, bpmStart: 120)]);
const b = Song(id: 'b', name: 'B', loop: true, sections: [SongSection(bars: 2, bpmStart: 120)]); // 4 s
const c = Song(id: 'c', name: 'C', sections: [SongSection(bars: 1, bpmStart: 60)]); // 4 s
const empty = Song(id: 'e', name: 'Empty');

Song? lookup(String id) => {'a': a, 'b': b, 'c': c, 'e': empty}[id];

class RecordingKeeper implements PlaybackKeeper {
  final List<String> calls = [];
  @override
  void Function(String command)? onCommand;
  @override
  Future<void> start({required String label, int? bpm}) async => calls.add('start');
  @override
  Future<void> stop() async => calls.add('stop');
}

Future<void> settle([int ms = 120]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('Playlist model', () {
    test('round trips through JSON', () {
      const p = Playlist(id: 'p', name: 'Gig', songIds: ['a', 'b', 'a'], pauseSeconds: 7, autoAdvance: false);
      final back = Playlist.fromJson(jsonDecode(jsonEncode(p.toJson())) as Map<String, dynamic>);
      expect(back.name, 'Gig');
      expect(back.songIds, ['a', 'b', 'a']);
      expect(back.pauseSeconds, 7);
      expect(back.autoAdvance, isFalse);
    });

    test('the pause is kept between 0 and 60 seconds', () {
      const p = Playlist(id: 'p');
      expect(p.copyWith(pauseSeconds: -3).pauseSeconds, 0);
      expect(p.copyWith(pauseSeconds: 500).pauseSeconds, maxPauseSeconds);
      expect(Playlist.fromJson({'id': 'x', 'pauseSeconds': 9999}).pauseSeconds, maxPauseSeconds);
    });

    test('damaged data is repaired, not trusted', () {
      final p = Playlist.fromJson({'id': 'x', 'songIds': ['a', 5, null, 'b'], 'pauseSeconds': 'soon'});
      expect(p.songIds, ['a', 'b']);
      expect(p.pauseSeconds, 4, reason: 'default');
      expect(p.autoAdvance, isTrue);
      expect(p.name, 'Untitled');
    });

    test('resolve skips songs that no longer exist', () {
      const p = Playlist(id: 'p', songIds: ['a', 'gone', 'b']);
      expect(p.resolve(lookup).map((s) => s.id), ['a', 'b']);
    });

    test('total length is the songs plus the pauses between them', () {
      const p = Playlist(id: 'p', songIds: ['a', 'b', 'c'], pauseSeconds: 5);
      expect(p.totalDuration(lookup), const Duration(seconds: 2 + 4 + 4 + 10));
      expect(p.copyWith(autoAdvance: false).totalDuration(lookup), const Duration(seconds: 10),
          reason: 'no pauses when you advance yourself');
      expect(const Playlist(id: 'q').totalDuration(lookup), Duration.zero);
      expect(const Playlist(id: 'q', songIds: ['a']).totalDuration(lookup), const Duration(seconds: 2),
          reason: 'one song has no pause after it');
    });
  });

  group('FilePlaylistRepository', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('playlists_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('saves and loads', () async {
      final repo = FilePlaylistRepository(directory: dir);
      expect(await repo.load(), isEmpty);
      await repo.save(const [Playlist(id: 'p', name: 'Gig', songIds: ['a'])]);
      final loaded = await FilePlaylistRepository(directory: dir).load();
      expect(loaded.single.name, 'Gig');
      expect(File('${dir.path}/metronome/playlists.json.tmp').existsSync(), isFalse);
    });

    test('a damaged file is set aside and the app starts empty', () async {
      final repo = FilePlaylistRepository(directory: dir);
      await repo.save(const [Playlist(id: 'p')]);
      final f = File('${dir.path}/metronome/playlists.json')..writeAsStringSync('nonsense {');
      expect(await repo.load(), isEmpty);
      expect(File('${f.path}.damaged').existsSync(), isTrue);
    });

    test('one broken playlist does not lose the others', () async {
      final repo = FilePlaylistRepository(directory: dir);
      await repo.save(const [Playlist(id: 'p', name: 'Good')]);
      final f = File('${dir.path}/metronome/playlists.json');
      final data = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      (data['playlists'] as List).insert(0, {'name': 'no id'});
      f.writeAsStringSync(jsonEncode(data));
      expect((await repo.load()).map((p) => p.name), ['Good']);
    });
  });

  group('PlaylistsController', () {
    late SongsController songs;
    late MemoryPlaylistRepository repo;
    late PlaylistsController pl;

    setUp(() async {
      songs = SongsController(MemorySongRepository([a, b, c]));
      await songs.load();
      repo = MemoryPlaylistRepository();
      pl = PlaylistsController(songs, repo);
      await pl.load();
    });
    tearDown(() {
      pl.dispose();
      songs.dispose();
    });

    test('create, edit, duplicate and delete are saved', () async {
      final p = pl.create(name: 'Gig');
      pl.update(p.copyWith(name: 'Friday'));
      final copy = pl.duplicate(p.id)!;
      expect(copy.name, 'Friday copy');
      expect(copy.id, isNot(p.id));
      pl.delete(p.id);
      await pl.flush();
      expect((await repo.load()).map((x) => x.name), ['Friday copy']);
    });

    test('songs can be added (also twice), removed and reordered', () {
      final p = pl.create();
      pl.addSong(p.id, 'a');
      pl.addSong(p.id, 'b');
      pl.addSong(p.id, 'a');
      expect(pl.byId(p.id)!.songIds, ['a', 'b', 'a']);
      pl.removeAt(p.id, 1);
      expect(pl.byId(p.id)!.songIds, ['a', 'a']);
      pl.addSong(p.id, 'c');
      pl.reorder(p.id, 2, 0); // c to the front
      expect(pl.byId(p.id)!.songIds, ['c', 'a', 'a']);
      pl.reorder(p.id, 0, 3); // front to the end (Flutter's newIndex convention)
      expect(pl.byId(p.id)!.songIds, ['a', 'a', 'c']);
    });

    test('unknown songs and bad positions are ignored', () {
      final p = pl.create();
      pl.addSong(p.id, 'nope');
      pl.removeAt(p.id, 5);
      pl.addSong('no-such-playlist', 'a');
      expect(pl.byId(p.id)!.songIds, isEmpty);
    });

    test('deleting a song removes it from every playlist, and that is saved', () async {
      final p1 = pl.create();
      final p2 = pl.create();
      pl.addSong(p1.id, 'a');
      pl.addSong(p1.id, 'b');
      pl.addSong(p2.id, 'b');
      pl.addSong(p2.id, 'b');
      songs.delete('b');
      expect(pl.byId(p1.id)!.songIds, ['a']);
      expect(pl.byId(p2.id)!.songIds, isEmpty);
      await pl.flush();
      expect((await repo.load()).map((x) => x.songIds.length), [1, 0]);
    });

    test('nothing is pruned before the songs have loaded', () async {
      final late = SongsController(MemorySongRepository([a]));
      final r = MemoryPlaylistRepository([const Playlist(id: 'p', songIds: ['a', 'zzz'])]);
      final c2 = PlaylistsController(late, r);
      await c2.load();
      expect(c2.byId('p')!.songIds, ['a', 'zzz'], reason: 'songs not loaded yet: keep everything');
      await late.load();
      expect(c2.byId('p')!.songIds, ['a'], reason: 'pruned once the songs are known');
      c2.dispose();
      late.dispose();
    });
  });

  group('controller hooks used by setlists', () {
    late FakeEngine engine;
    late RecordingKeeper keeper;
    late MetronomeController ctl;
    setUp(() {
      engine = FakeEngine();
      keeper = RecordingKeeper();
      ctl = MetronomeController(engine, testLibrary, keeper: keeper);
    });
    tearDown(() => ctl.dispose());

    test('a song that ends by itself is reported, a stopped one is not', () async {
      final seen = <String>[];
      ctl.onSongFinished = (s) => seen.add(s.id);
      ctl.playSong(a);
      ctl.stop();
      await settle();
      expect(seen, isEmpty, reason: 'stopped by the user');
      ctl.playSong(a);
      engine.running = false;
      await settle();
      expect(seen, ['a']);
    });

    test('loop can be overridden', () {
      ctl.playSong(b); // the song says Repeat
      expect(engine.loop, isTrue);
      ctl.playSong(b, loop: false);
      expect(engine.loop, isFalse);
      ctl.stop();
    });

    test('holding the background keeps the service alive between songs', () async {
      ctl.holdBackground(true);
      ctl.playSong(a);
      ctl.stop();
      expect(keeper.calls, ['start'], reason: 'no stop while held');
      ctl.holdBackground(false);
      expect(keeper.calls, ['start', 'stop'], reason: 'released when nothing plays');
    });
  });

  group('PlaylistRunner', () {
    late FakeEngine engine;
    late RecordingKeeper keeper;
    late MetronomeController ctl;
    late SongsController songs;
    late PlaylistsController pl;
    late PlaylistRunner run;
    late Playlist list;

    Future<void> build({
      int pause = 2,
      bool auto = true,
      List<Song> library = const [a, b, c],
      List<String> ids = const ['a', 'b', 'c'],
    }) async {
      engine = FakeEngine();
      keeper = RecordingKeeper();
      ctl = MetronomeController(engine, testLibrary, keeper: keeper);
      songs = SongsController(MemorySongRepository(library));
      await songs.load();
      pl = PlaylistsController(songs, MemoryPlaylistRepository());
      await pl.load();
      list = pl.create(name: 'Gig');
      pl.update(list.copyWith(songIds: ids, pauseSeconds: pause, autoAdvance: auto));
      list = pl.byId(list.id)!;
      run = PlaylistRunner(
          controller: ctl, songs: songs, playlists: pl, secondUnit: const Duration(milliseconds: 40));
    }

    tearDown(() {
      run.dispose();
      pl.dispose();
      songs.dispose();
      ctl.dispose();
    });

    String playing() => ctl.activeSong?.id ?? '-';

    /// Simulate the engine reaching the end of the current song.
    Future<void> endSong() async {
      engine.running = false;
      await settle(50); // the controller polls every 30 ms
    }

    test('starts with the first song, once through (Repeat is ignored)', () async {
      await build(ids: ['b', 'a']);
      run.start(list);
      expect(run.phase, RunPhase.playing);
      expect(run.index, 0);
      expect(run.count, 2);
      expect(playing(), 'b');
      expect(engine.loop, isFalse, reason: 'song B says Repeat, a setlist plays it once');
      expect(run.isRunning(list.id), isTrue);
      expect(run.isRunning('other'), isFalse);
      expect(run.currentSong!.id, 'b');
      expect(run.nextSong!.id, 'a');
      run.stop();
    });

    test('when a song ends it pauses, counts down, then starts the next', () async {
      await build(pause: 3);
      run.start(list);
      await endSong();
      expect(run.phase, RunPhase.pausing);
      expect(run.countdown, inInclusiveRange(1, 3));
      expect(ctl.playing, isFalse, reason: 'silence during the pause');
      await settle(160);
      expect(run.phase, RunPhase.playing);
      expect(run.index, 1);
      expect(playing(), 'b');
      expect(engine.running, isTrue);
      run.stop();
    });

    test('with no pause the next song follows straight away', () async {
      await build(pause: 0);
      run.start(list);
      await endSong();
      await settle(60);
      expect(run.index, 1);
      expect(playing(), 'b');
      run.stop();
    });

    test('after the last song it is finished, and the background service is released', () async {
      await build(pause: 0, ids: ['a', 'c']);
      run.start(list);
      await endSong();
      await settle(60);
      expect(playing(), 'c');
      await endSong();
      expect(run.phase, RunPhase.finished);
      expect(run.running, isFalse);
      expect(ctl.playing, isFalse);
      expect(keeper.calls.where((x) => x == 'stop').length, 1, reason: 'stopped once, at the very end');
      expect(keeper.calls.last, 'stop');
    });

    test('the background service stays on through the whole setlist', () async {
      await build(pause: 1);
      run.start(list);
      await endSong();
      await settle(100);
      expect(keeper.calls, ['start', 'start'], reason: 'started for each song, never stopped between');
      run.stop();
      await settle(30);
      expect(keeper.calls.last, 'stop');
    });

    test('with auto-advance off it waits for Next', () async {
      await build(auto: false);
      run.start(list);
      await endSong();
      expect(run.phase, RunPhase.waiting);
      await settle(80);
      expect(run.phase, RunPhase.waiting, reason: 'still waiting');
      expect(ctl.playing, isFalse);
      run.next();
      expect(run.phase, RunPhase.playing);
      expect(playing(), 'b');
      run.stop();
    });

    test('Next and Previous move through the list', () async {
      await build();
      run.start(list);
      run.next();
      expect(playing(), 'b');
      run.next();
      expect(playing(), 'c');
      run.previous();
      expect(playing(), 'b');
      run.previous();
      run.previous();
      expect(playing(), 'a', reason: 'Previous on the first restarts it');
      expect(run.index, 0);
      run.next();
      run.next();
      run.next();
      expect(run.phase, RunPhase.finished, reason: 'Next after the last ends the setlist');
      expect(ctl.playing, isFalse);
    });

    test('it can start from any song', () async {
      await build();
      run.start(list, from: 2);
      expect(run.index, 2);
      expect(playing(), 'c');
      run.stop();
    });

    test('stopping from the metronome ends the setlist and it stays ended', () async {
      await build();
      run.start(list);
      ctl.stop(); // the user presses Stop
      expect(run.phase, RunPhase.idle);
      await settle(100);
      expect(ctl.playing, isFalse);
      expect(run.phase, RunPhase.idle);
    });

    test('the runner stop button stops the music too', () async {
      await build();
      run.start(list);
      run.stop();
      expect(run.phase, RunPhase.idle);
      expect(ctl.playing, isFalse);
      expect(engine.running, isFalse);
    });

    test('starting something else while a song plays ends the setlist', () async {
      await build();
      run.start(list);
      ctl.play(); // live metronome
      expect(run.phase, RunPhase.idle);
      expect(ctl.playing, isTrue, reason: 'what the user started keeps playing');
      ctl.stop();
    });

    test('starting something else during the pause ends the setlist and does not start the next song', () async {
      await build(pause: 5);
      run.start(list);
      await endSong();
      expect(run.phase, RunPhase.pausing);
      ctl.play();
      expect(run.phase, RunPhase.idle);
      await settle(120);
      expect(ctl.activeSong, isNull, reason: 'the live metronome, not song B');
      ctl.stop();
    });

    test('songs that are empty or gone are skipped', () async {
      await build(library: const [a, c, empty], ids: ['e', 'a', 'gone', 'c']);
      run.start(list);
      expect(run.count, 2);
      expect(playing(), 'a');
      run.stop();
    });

    test('a playlist with nothing playable does not start', () async {
      await build(library: const [empty], ids: ['e']);
      run.start(list);
      expect(run.phase, RunPhase.idle);
      expect(ctl.playing, isFalse);
    });

    test('deleting the playlist that is running stops it', () async {
      await build();
      run.start(list);
      pl.delete(list.id);
      expect(run.phase, RunPhase.idle);
      expect(ctl.playing, isFalse);
    });

    test('a song deleted during the pause is skipped', () async {
      await build(pause: 4);
      run.start(list);
      await endSong();
      songs.delete('b');
      await settle(240);
      expect(playing(), 'c');
      run.stop();
    });

    test('the pause setting is read when the song ends, so edits apply immediately', () async {
      await build(pause: 30, ids: ['a', 'b']);
      run.start(list);
      pl.update(pl.byId(list.id)!.copyWith(pauseSeconds: 3));
      await endSong();
      expect(run.countdown, inInclusiveRange(2, 3), reason: 'the new 3 s, not the old 30 s');
      await settle(200);
      expect(playing(), 'b');
      run.stop();
    });

    test('notifies listeners as the setlist moves', () async {
      await build(pause: 1, ids: ['a', 'b']);
      var n = 0;
      run.addListener(() => n++);
      run.start(list);
      await endSong();
      await settle(100);
      run.stop();
      expect(n, greaterThanOrEqualTo(4));
    });
  });
}
