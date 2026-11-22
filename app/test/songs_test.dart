import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/metronome_controller.dart';
import 'package:metronome_app/state/songs_controller.dart';

import 'controller_test.dart' show testLibrary;

const demo = Song(id: 'a', name: 'Demo', loop: true, sections: [
  SongSection(name: 'Intro', bars: 4, bpmStart: 100, countInBars: 2),
  SongSection(bars: 2, bpmStart: 120, num: 7, den: 8, groups: [2, 2, 3]),
  SongSection(bars: 4, bpmStart: 90, bpmEnd: 140, subdiv: 2),
]);

void main() {
  group('Song model', () {
    test('survives a JSON round trip', () {
      final back = Song.fromJson(jsonDecode(jsonEncode(demo.toJson())) as Map<String, dynamic>);
      expect(back.name, 'Demo');
      expect(back.loop, isTrue);
      expect(back.sections.length, 3);
      expect(back.sections[1].groups, [2, 2, 3]);
      expect(back.sections[2].isRamp, isTrue);
      expect(back.sections[2].bpmEnd, 140);
      expect(back.sections[0].countInBars, 2);
    });

    test('out-of-range and missing values are repaired, not trusted', () {
      final s = SongSection.fromJson({
        'bars': 0,
        'bpmStart': 9999,
        'num': 99,
        'den': 3,
        'subdiv': 50,
        'countInBars': -4,
        'groups': [5, 5],
      });
      expect(s.bars, 1);
      expect(s.bpmStart, maxSongBpm);
      expect(s.num, 16);
      expect(s.den, 4);
      expect(s.subdiv, 8);
      expect(s.countInBars, 0);
      expect(s.groups, isEmpty, reason: 'grouping that does not add up is dropped');
      final empty = SongSection.fromJson({});
      expect(empty.bars, 8);
      expect(empty.bpmStart, 120);
    });

    test('a section cue survives JSON, copyWith and the engine conversion', () {
      const s = SongSection(bars: 4, cue: CueWord.chorus);
      final back = SongSection.fromJson(s.toJson());
      expect(back.cue, CueWord.chorus);
      expect(s.toJson()['cue'], 'chorus');
      expect(s.copyWith(bars: 9).cue, CueWord.chorus, reason: 'kept by default');
      expect(s.copyWith(cue: CueWord.outro).cue, CueWord.outro);
      expect(s.copyWith(clearCue: true).cue, isNull);
      expect(s.toEngine().cue, CueWord.chorus);
      expect(const SongSection().toJson().containsKey('cue'), isFalse);
      // unknown or missing cue names in a file simply mean no cue
      expect(SongSection.fromJson({'cue': 'kazoo-solo'}).cue, isNull);
      expect(SongSection.fromJson({}).cue, isNull);
      // every cue word is stored under a stable key and found again
      for (final w in CueWord.values) {
        expect(CueWord.fromKey(w.key), w);
      }
    });

    test('a new meter is played straight; a grouping is chosen afterwards', () {
      const s = SongSection();
      expect(s.withMeter(7, 8).groups, isEmpty);
      expect(s.withMeter(6, 8).groups, isEmpty);
      expect(s.withMeter(3, 4).groups, isEmpty);
      final grouped = s.withMeter(7, 8).copyWith(groups: [2, 2, 3]);
      expect(grouped.groups, [2, 2, 3]);
      expect(grouped.copyWith(groups: const <int>[]).groups, isEmpty, reason: 'back to straight');
      // changing the meter clears an old grouping; a numerator change that breaks it drops it
      expect(grouped.withMeter(8, 8).groups, isEmpty);
      expect(grouped.copyWith(num: 5).groups, isEmpty);
    });

    test('summary and totals', () {
      expect(demo.totalBars, 10);
      expect(demo.summary, '3 sections · 10 bars · 90–140 BPM');
      expect(const Song(id: 'x').summary, 'No sections yet');
      expect(
          const Song(id: 'x', sections: [SongSection(bars: 1, bpmStart: 80)]).summary,
          '1 section · 1 bar · 80 BPM');
    });

    test('duration: count-in plus bars, steady tempo', () {
      // 1 bar count-in + 2 bars of 4/4 at 120 = 12 beats * 0.5 s
      const s = SongSection(bars: 2, bpmStart: 120, countInBars: 1);
      expect(s.seconds(), closeTo(6.0, 1e-9));
      expect(formatDuration(const Duration(seconds: 125)), '2:05');
    });

    test('engine sections mirror the song', () {
      final e = demo.toEngineSections();
      expect(e.length, 3);
      expect(e[1].num, 7);
      expect(e[1].groups, [2, 2, 3]);
      expect(e[2].bpmEnd, 140);
    });
  });

  group('FileSongRepository', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('songs_test'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('saves and loads', () async {
      final repo = FileSongRepository(directory: dir);
      expect(await repo.load(), isEmpty);
      await repo.save([demo]);
      final loaded = await FileSongRepository(directory: dir).load();
      expect(loaded.single.id, 'a');
      expect(loaded.single.sections.length, 3);
    });

    test('a damaged file is set aside and the app starts empty', () async {
      final repo = FileSongRepository(directory: dir);
      await repo.save([demo]);
      final file = File('${dir.path}/metronome/songs.json');
      file.writeAsStringSync('{ this is not json');
      expect(await repo.load(), isEmpty);
      expect(File('${file.path}.damaged').existsSync(), isTrue);
    });

    test('one broken song does not lose the others', () async {
      final repo = FileSongRepository(directory: dir);
      await repo.save([demo]);
      final file = File('${dir.path}/metronome/songs.json');
      final data = jsonDecode(file.readAsStringSync()) as Map<String, dynamic>;
      (data['songs'] as List).insert(0, {'name': 'no id'});
      file.writeAsStringSync(jsonEncode(data));
      expect((await repo.load()).map((s) => s.id), ['a']);
    });

    test('leaves no temporary file behind', () async {
      final repo = FileSongRepository(directory: dir);
      await repo.save([demo]);
      expect(File('${dir.path}/metronome/songs.json.tmp').existsSync(), isFalse);
    });
  });

  group('SongsController', () {
    test('create, edit, duplicate and delete are all saved', () async {
      final repo = MemorySongRepository();
      final c = SongsController(repo);
      await c.load();
      expect(c.loaded, isTrue);
      final s = c.create(name: 'First');
      expect(s.sections.length, 1);
      c.update(s.copyWith(name: 'Renamed'));
      final copy = c.duplicate(s.id)!;
      expect(copy.name, 'Renamed copy');
      expect(copy.id, isNot(s.id));
      expect(c.songs.map((e) => e.name), ['Renamed', 'Renamed copy']);
      c.delete(s.id);
      await c.flush();
      final saved = await repo.load();
      expect(saved.map((e) => e.name), ['Renamed copy']);
    });

    test('songs reload from the repository', () async {
      final c = SongsController(MemorySongRepository([demo]));
      await c.load();
      expect(c.songs.single.name, 'Demo');
      expect(c.byId('a'), isNotNull);
      expect(c.byId('nope'), isNull);
    });
  });

  group('Song playback through the controller', () {
    late FakeEngine engine;
    late MetronomeController c;
    setUp(() {
      engine = FakeEngine();
      c = MetronomeController(engine, testLibrary);
    });
    tearDown(() => c.dispose());

    test('playSong sends every section to the engine and starts it', () {
      c.playSong(demo);
      expect(c.playing, isTrue);
      expect(c.activeSong?.id, 'a');
      expect(engine.song.length, 3);
      expect(engine.song[1].den, 8);
      expect(engine.loop, isTrue);
      expect(engine.running, isTrue);
    });

    test('stopping puts the live metronome back in the engine', () {
      c.setBpm(95);
      c.playSong(demo);
      c.stop();
      expect(c.activeSong, isNull);
      expect(engine.song.length, 1);
      expect(engine.song.single.bpmStart, 95);
      expect(engine.song.single.bars, 0);
    });

    test('live tempo edits do not disturb a playing song', () {
      c.playSong(demo);
      c.setBpm(200);
      expect(engine.song.length, 3);
      c.stop();
      expect(engine.song.single.bpmStart, 200);
    });

    test('starting the live metronome while a song plays replaces the song', () {
      c.playSong(demo);
      c.play();
      expect(c.activeSong, isNull);
      expect(engine.song.length, 1);
      expect(engine.running, isTrue);
    });

    test('an empty song does nothing', () {
      c.playSong(const Song(id: 'e'));
      expect(c.playing, isFalse);
    });

    test('when the engine reports the song finished, playback stops by itself', () async {
      c.playSong(demo);
      engine.running = false; // the engine reached the end
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(c.playing, isFalse);
      expect(c.activeSong, isNull);
      expect(engine.song.length, 1, reason: 'live metronome restored');
    });
  });
}
