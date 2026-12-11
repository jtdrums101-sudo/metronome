import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/drums/groove_library.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/songs/song_library.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/drums_controller.dart';

import 'controller_test.dart' show testLibrary;
import 'nav_helper.dart';

Future<SongLibrary> real() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  return SongLibrary.load();
}

void main() {
  test('the shipped library parses, with real tempos and layouts that use known grooves', () async {
    final lib = await real();
    expect(lib.songs.length, greaterThanOrEqualTo(20));
    expect(lib.artists, containsAll(['Metallica', 'Iron Maiden', 'Judas Priest']));
    final grooves = GrooveLibrary();
    final ids = {for (final s in lib.songs) s.id};
    expect(ids.length, lib.songs.length, reason: 'unique ids');
    for (final s in lib.songs) {
      expect(s.bpm, inInclusiveRange(60, 260), reason: s.title);
      expect(s.sections, isNotEmpty, reason: s.title);
      expect(s.tempoNote, isNotEmpty, reason: s.title);
      // total bars is about the studio running time at that tempo
      final parts = s.length.split(':');
      final secs = int.parse(parts[0]) * 60 + int.parse(parts[1]);
      final played = s.bars * 4 * 60 / s.bpm;
      expect((played - secs).abs() / secs, lessThan(0.2), reason: '${s.title}: $played s vs $secs s');
      for (final sec in s.sections) {
        expect(grooves.byId(sec.groove!), isNotNull, reason: '${s.title}/${sec.name}: ${sec.groove}');
        if (sec.fill != null) expect(grooves.byId(sec.fill!), isNotNull);
        expect(sec.bpmStart, s.bpm);
      }
    }
  });

  test('toSong makes an editable copy with a count-in and a fresh id', () async {
    final s = (await real()).songs.first;
    final song = s.toSong('new-1');
    expect(song.id, 'new-1');
    expect(song.name, '${s.artist} - ${s.title}');
    expect(song.sections.first.countInBars, 1);
    expect(song.sections[1].countInBars, 0);
    expect(song.sections.length, s.sections.length);
    expect(song.hasDrums, isTrue);
  });

  test('damaged entries are skipped', () {
    final lib = SongLibrary.parse('{"songs":[{"id":"a"},{"id":"b","title":"T","bpm":100,"sections":[{"bars":4}]},5]}');
    expect(lib.songs.map((s) => s.id), ['b']);
    expect(SongLibrary.parse('[]').songs, isEmpty);
  });

  testWidgets('Songs > New song > From the library adds a copy and opens it', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final repo = MemorySongRepository();
    final lib = await tester.runAsync(real);
    await tester.pumpWidget(MetronomeApp(
      engine: FakeEngine(),
      library: testLibrary,
      songRepository: repo,
      grooves: GrooveLibrary(),
      jamRepository: MemoryJamRepository(),
      songLibrary: Future.value(lib),
    ));
    await tester.pumpAndSettle();
    await goToTab(tester, 'Songs');
    await tester.tap(find.byType(FloatingActionButton));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-library')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('library-note')), findsOneWidget);
    expect(find.text('Enter Sandman'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('library-search')), 'priest');
    await tester.pumpAndSettle();
    expect(find.text('Enter Sandman'), findsNothing);
    expect(find.text('Painkiller'), findsOneWidget);
    await tester.tap(find.text('Painkiller'));
    await tester.pumpAndSettle();
    expect(find.textContaining('207'), findsWidgets);
    await tester.tap(find.byKey(const Key('library-add')));
    await tester.pumpAndSettle();
    final saved = await repo.load();
    expect(saved.single.name, 'Judas Priest - Painkiller');
    expect(find.text('Judas Priest - Painkiller'), findsWidgets, reason: 'the editor is open');
    expect(tester.takeException(), isNull);
  });
}
