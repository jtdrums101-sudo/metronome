import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/drums/builtin_grooves.dart';
import 'package:metronome_app/drums/drum.dart';
import 'package:metronome_app/drums/drum_kit.dart';
import 'package:metronome_app/drums/groove.dart';
import 'package:metronome_app/drums/groove_library.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/ffi_engine.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/export/export_options.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/state/metronome_controller.dart';

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

MetronomeController _controller(FakeEngine e, {GrooveLibrary? grooves}) {
  TestWidgetsFlutterBinding.ensureInitialized();
  return MetronomeController(e, SoundLibrary.fromEngine(e), grooves: grooves);
}

const _rock = 'rock-basic';

void main() {
  group('Groove', () {
    test('text rows become hit strengths, spaces are ignored', () {
      final g = Groove.rows(id: 'g', name: 'g', rows: {Drum.kick: 'X... o... x... ....'});
      expect(g.steps, 16);
      expect([g.hit(Drum.kick, 0), g.hit(Drum.kick, 4), g.hit(Drum.kick, 8), g.hit(Drum.kick, 1)],
          [hitLoud, hitSoft, hitNormal, hitOff]);
      expect(g.hit(Drum.snare, 0), hitOff, reason: 'a drum with no hits is silent');
      expect(g.hits.keys, [Drum.kick], reason: 'empty rows are not kept');
    });

    test('the engine grid has one row per drum, row after row', () {
      final g = Groove.rows(id: 'g', name: 'g', rows: {Drum.snare: '....X...'}, stepsPerBeat: 2);
      final grid = g.toGrid();
      expect(grid.length, Drum.values.length * 8);
      expect(grid[Drum.snare.index * 8 + 4], hitLoud);
      expect(grid.where((v) => v > 0).length, 1);
    });

    test('JSON round trip keeps everything', () {
      final g = builtInGrooves.firstWhere((x) => x.id == 'seven-eight');
      final back = Groove.fromJson(g.toJson());
      expect(back.id, g.id);
      expect(back.steps, 14);
      expect(back.stepsPerBeat, 2);
      expect(back.num, 7);
      expect(back.den, 8);
      for (final d in Drum.values) {
        for (var s = 0; s < g.steps; s++) {
          expect(back.hit(d, s), g.hit(d, s), reason: '${d.label} step $s');
        }
      }
      expect(Groove.fromJson(builtInGrooves.firstWhere((x) => x.isFill).toJson()).isFill, isTrue);
    });

    test('damaged JSON is tolerated', () {
      final g = Groove.fromJson({'id': 'x', 'steps': 999, 'stepsPerBeat': 99, 'hits': {'kick': '39a1'}});
      expect(g.steps, maxGrooveSteps);
      expect(g.stepsPerBeat, 12);
      expect(g.hit(Drum.kick, 0), hitLoud);
      expect(g.hit(Drum.kick, 3), hitSoft);
      expect(g.hit(Drum.kick, 1), hitLoud, reason: '9 is capped to the loudest');
      expect(g.hit(Drum.kick, 2), hitOff, reason: 'a letter is no hit');
    });

    test('withHit edits one step and leaves the original alone', () {
      final g = Groove.rows(id: 'g', name: 'g', rows: {Drum.kick: 'X...'}, stepsPerBeat: 1);
      final e = g.withHit(Drum.snare, 2, hitNormal);
      expect(e.hit(Drum.snare, 2), hitNormal);
      expect(g.hit(Drum.snare, 2), hitOff);
    });

    test('fitsMeter says whether the grid is exactly one bar', () {
      final g = builtInGrooves.firstWhere((x) => x.id == 'rock-basic');
      expect(g.fitsMeter(4), isTrue);
      expect(g.fitsMeter(7), isFalse);
    });
  });

  group('built-in grooves', () {
    test('ids are unique and every groove has hits on valid steps', () {
      final ids = builtInGrooves.map((g) => g.id).toSet();
      expect(ids.length, builtInGrooves.length);
      expect(builtInGrooves.where((g) => !g.isFill).length, greaterThanOrEqualTo(10));
      expect(builtInGrooves.where((g) => g.isFill).length, greaterThanOrEqualTo(3));
      for (final g in builtInGrooves) {
        expect(g.builtIn, isTrue);
        expect(g.hits, isNotEmpty, reason: g.name);
        for (final row in g.hits.values) {
          expect(row.length, g.steps, reason: g.name);
        }
      }
    });

    test('each groove fills exactly the bar it is written for', () {
      for (final g in builtInGrooves.where((g) => !g.isFill)) {
        expect(g.fitsMeter(g.num), isTrue, reason: '${g.name}: ${g.steps} steps, ${g.num}/${g.den}');
      }
    });
  });

  group('GrooveLibrary', () {
    test('built-ins cannot be edited: editing makes your own copy, saved', () async {
      final repo = MemoryGrooveRepository();
      final lib = GrooveLibrary(repository: repo);
      final builtIn = lib.byId(_rock)!;
      final mine = lib.editableCopy(builtIn);
      expect(mine.builtIn, isFalse);
      expect(mine.name, 'Rock - basic (mine)');
      expect(lib.userGrooves, hasLength(1));
      expect(lib.byId(_rock)!.builtIn, isTrue, reason: 'the original stays');
      // an own groove is edited in place
      expect(lib.editableCopy(mine).id, mine.id);
      lib.update(mine.withHit(Drum.kick, 1, hitLoud));
      expect(lib.byId(mine.id)!.hit(Drum.kick, 1), hitLoud);
      expect(repo.saveCount, greaterThanOrEqualTo(2));

      final restored = GrooveLibrary(repository: repo);
      await restored.restore();
      expect(restored.byId(mine.id)!.hit(Drum.kick, 1), hitLoud);
    });

    test('update ignores built-ins; duplicate, blank and delete work', () {
      final lib = GrooveLibrary();
      lib.update(lib.byId(_rock)!.copyWith(name: 'hacked'));
      expect(lib.byId(_rock)!.name, 'Rock - basic');
      final copy = lib.duplicate(lib.byId(_rock)!);
      final blank = lib.createBlank(name: 'Mine', isFill: true);
      expect(lib.fills.first.id, blank.id, reason: 'your own come first');
      expect(lib.grooves.first.id, copy.id);
      lib.delete(copy.id);
      expect(lib.byId(copy.id), isNull);
      expect(lib.all.length, builtInGrooves.length + 1);
    });

    test('a damaged groove file loses only that groove', () async {
      final dir = Directory.systemTemp.createTempSync('grooves');
      addTearDown(() => dir.deleteSync(recursive: true));
      final repo = FileGrooveRepository(directory: dir);
      expect(await repo.load(), isEmpty);
      await repo.save([Groove.rows(id: 'u-1', name: 'One', rows: {Drum.kick: 'X...'})]);
      expect((await repo.load()).single.name, 'One');
      final file = File('${dir.path}/metronome/grooves.json');
      file.writeAsStringSync('{"grooves": [{"id": "ok", "name": "Ok", "hits": {}}, 5, "x"]}');
      expect((await repo.load()).map((g) => g.id), ['ok']);
      file.writeAsStringSync('not json');
      expect(await repo.load(), isEmpty);
    });
  });

  group('songs with drums', () {
    test('groove, fill, drums and click survive JSON', () {
      final song = Song(
        id: 's',
        drums: false,
        click: false,
        sections: const [SongSection(groove: _rock, fill: 'fill-snare'), SongSection()],
      );
      final back = Song.fromJson(song.toJson());
      expect(back.sections[0].groove, _rock);
      expect(back.sections[0].fill, 'fill-snare');
      expect(back.sections[1].groove, isNull);
      expect(back.drums, isFalse);
      expect(back.click, isFalse);
      expect(back.hasDrums, isTrue);
    });

    test('old songs (no drum fields) load with the click on and no drums', () {
      final back = Song.fromJson({
        'id': 'old',
        'sections': [
          {'bars': 4, 'bpmStart': 100}
        ]
      });
      expect(back.click, isTrue);
      expect(back.drums, isTrue);
      expect(back.hasDrums, isFalse);
      expect(back.toJson().containsKey('drums'), isFalse, reason: 'old files stay as they were');
    });

    test('copyWith can set and clear a groove', () {
      const s = SongSection(groove: _rock, fill: 'fill-snare');
      expect(s.copyWith(clearGroove: true).groove, isNull);
      expect(s.copyWith(clearFill: true).fill, isNull);
      expect(s.copyWith(bars: 2).groove, _rock);
    });
  });

  group('controller sends drums to the engine', () {
    test('a song plays with its grooves: one pattern per distinct groove', () {
      final e = FakeEngine();
      final c = _controller(e);
      const song = Song(id: 's', sections: [
        SongSection(bars: 4, groove: _rock, fill: 'fill-snare'),
        SongSection(bars: 4, groove: _rock),
        SongSection(bars: 4),
        SongSection(bars: 2, groove: 'funk'),
      ]);
      c.playSong(song);
      expect(e.drumsEnabled, isTrue);
      expect(e.drumsClickOn, isTrue);
      expect(e.patterns.length, 3, reason: 'rock, its fill and funk');
      expect(e.sectionDrums[0]!.pattern, e.sectionDrums[1]!.pattern, reason: 'the same groove shares a pattern');
      expect(e.sectionDrums[0]!.fill, isNot(-1));
      expect(e.sectionDrums[1]!.fill, -1);
      expect(e.sectionDrums[2]!, (pattern: -1, fill: -1));
      final rock = e.patterns[e.sectionDrums[0]!.pattern]!;
      expect(rock.steps, 16);
      expect(rock.grid.length, Drum.values.length * 16);
      c.dispose();
    });

    test('Click and Drums switches; a song is never left silent', () {
      final e = FakeEngine();
      final c = _controller(e);
      const base = Song(id: 's', sections: [SongSection(bars: 2, groove: _rock)]);
      c.playSong(base.copyWith(click: false));
      expect(e.drumsEnabled, isTrue);
      expect(e.drumsClickOn, isFalse, reason: 'drums only');
      c.stop();
      c.playSong(base.copyWith(drums: false));
      expect(e.drumsEnabled, isFalse, reason: 'click only');
      expect(e.drumsClickOn, isTrue);
      c.stop();
      c.playSong(base.copyWith(drums: false, click: false));
      expect(e.drumsClickOn, isTrue, reason: 'both off would be silence: the click stays on');
      c.stop();
      c.playSong(const Song(id: 'n', click: false, sections: [SongSection(bars: 2)]));
      expect(e.drumsEnabled, isFalse);
      expect(e.drumsClickOn, isTrue, reason: 'no grooves and no click would be silence too');
      c.dispose();
    });

    test('the live metronome never plays drums, also after a song', () {
      final e = FakeEngine();
      final c = _controller(e);
      expect(e.drumsEnabled, isFalse);
      c.playSong(const Song(id: 's', sections: [SongSection(bars: 2, groove: _rock)]));
      expect(e.drumsEnabled, isTrue);
      c.stop();
      expect(e.drumsEnabled, isFalse);
      expect(e.drumsClickOn, isTrue);
      c.play();
      expect(e.drumsEnabled, isFalse);
      c.dispose();
    });

    test('a deleted groove leaves its section quiet, the rest plays', () {
      final e = FakeEngine();
      final lib = GrooveLibrary();
      final c = _controller(e, grooves: lib);
      final mine = lib.createBlank();
      final song = Song(id: 's', sections: [
        SongSection(bars: 2, groove: mine.id),
        const SongSection(bars: 2, groove: _rock),
      ]);
      lib.delete(mine.id);
      c.playSong(song);
      expect(e.sectionDrums[0]!.pattern, -1);
      expect(e.sectionDrums[1]!.pattern, isNot(-1));
      c.dispose();
    });

    test('export mixes drums in only when asked, and puts the live settings back', () {
      final e = FakeEngine();
      final c = _controller(e);
      final dir = Directory.systemTemp.createTempSync('exp');
      addTearDown(() => dir.deleteSync(recursive: true));
      const song = Song(id: 's', sections: [SongSection(bars: 2, groove: _rock)]);
      c.renderSong(song, const ExportOptions(), '${dir.path}/a.wav');
      expect(e.drumsEnabled, isFalse, reason: 'live metronome restored afterwards');
      // the options at the moment of rendering are what counts: check with a hook
      var seen = <bool>[];
      final probe = _ProbeEngine(onExport: (en) => seen.add(en.drumsEnabled));
      final c2 = _controller(probe);
      c2.renderSong(song, const ExportOptions(includeDrums: true), '${dir.path}/b.wav');
      c2.renderSong(song, const ExportOptions(), '${dir.path}/c.wav');
      c2.renderSong(song, const ExportOptions(includeDrums: true, includeClick: false), '${dir.path}/d.wav');
      expect(seen, [true, false, true]);
      expect(probe.clickAtExport, [true, true, false]);
      c.dispose();
      c2.dispose();
    });
  });

  group('shipped drum kit (real assets)', () {
    test('every drum loads with three hit strengths, in level order', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final e = FakeEngine();
      final kit = await DrumKit.load(e);
      expect(kit.available, isTrue);
      expect(kit.soundIds.length, Drum.values.length * drumLayers);
      expect(kit.soundIds.every((id) => id >= 0), isTrue, reason: 'no drum missing');
      expect(kit.soundIds.toSet().length, kit.soundIds.length, reason: 'each hit is its own sound');
      expect(e.loadedLengths.length, 42);
    });
  });

  group('drums through the real core', () {
    final lib = _libPath();
    final skip = lib == null ? 'core library not built (run core/build.sh)' : false;

    test('a song with a groove exports sound that the click alone does not have', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final e = FfiEngine(openAudio: false, libraryPath: lib);
      addTearDown(e.dispose);
      final kit = await DrumKit.load(e);
      final c = MetronomeController(e, SoundLibrary.fromEngine(e), drumKit: kit);
      final dir = Directory.systemTemp.createTempSync('drums');
      addTearDown(() => dir.deleteSync(recursive: true));
      const song = Song(id: 's', sections: [SongSection(bars: 2, bpmStart: 120, groove: _rock, fill: 'fill-snare')]);

      int frames(ExportOptions o, String name) => c.renderSong(song, o, '${dir.path}/$name.wav');
      final clickOnly = frames(const ExportOptions(), 'click');
      final both = frames(const ExportOptions(includeDrums: true), 'both');
      final drumsOnly = frames(const ExportOptions(includeDrums: true, includeClick: false), 'drums');
      // 2 bars of 4/4 at 120 = 4 s, plus the last hit's ring-out when it is longer
      expect(clickOnly, greaterThanOrEqualTo(48000 * 4));
      expect(both, greaterThanOrEqualTo(48000 * 4));
      expect(drumsOnly, greaterThanOrEqualTo(48000 * 4));

      double peak(String name) {
        final b = File('${dir.path}/$name.wav').readAsBytesSync();
        final d = ByteData.sublistView(Uint8List.fromList(b));
        var p = 0.0;
        for (var i = 44; i + 3 <= b.length; i += 3) {
          var v = d.getUint8(i) | (d.getUint8(i + 1) << 8) | (d.getInt8(i + 2) << 16);
          if (v.abs() > p) p = v.abs().toDouble();
        }
        return p / 8388608.0;
      }

      final bytes = {for (final n in ['click', 'both', 'drums']) n: File('${dir.path}/$n.wav').readAsBytesSync()};
      expect(bytes['both'], isNot(bytes['click']), reason: 'drums change the audio');
      expect(bytes['drums'], isNot(bytes['both']), reason: 'the click is in "both" and not in "drums"');
      expect(peak('drums'), greaterThan(0.1), reason: 'the kick and snare are loud');
      expect(peak('both'), lessThanOrEqualTo(1.0));
    }, skip: skip);
  });
}

/// A fake engine that notes the drum state at the moment of exporting.
class _ProbeEngine extends FakeEngine {
  _ProbeEngine({required this.onExport});
  final void Function(_ProbeEngine) onExport;
  final List<bool> clickAtExport = [];

  @override
  int exportAudio(String path,
      {required format, required int bits, int sampleRate = 48000, int channels = 2}) {
    onExport(this);
    clickAtExport.add(drumsClickOn);
    return super.exportAudio(path, format: format, bits: bits, sampleRate: sampleRate, channels: channels);
  }
}
