import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/drums/drum.dart';
import 'package:metronome_app/drums/groove_library.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/drums_controller.dart';

import 'controller_test.dart' show testLibrary;
import 'nav_helper.dart';

class Rig {
  Rig(this.engine, this.grooves, this.jam, this.songs);
  final FakeEngine engine;
  final GrooveLibrary grooves;
  final MemoryJamRepository jam;
  final MemorySongRepository songs;
}

Future<Rig> pump(
  WidgetTester tester, {
  Size size = const Size(800, 2400),
  List<Song> songs = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  final grooves = GrooveLibrary(repository: MemoryGrooveRepository());
  final jam = MemoryJamRepository();
  final repo = MemorySongRepository(songs);
  await tester.pumpWidget(MetronomeApp(
    engine: engine,
    library: testLibrary,
    songRepository: repo,
    grooves: grooves,
    jamRepository: jam,
  ));
  await tester.pumpAndSettle();
  return Rig(engine, grooves, jam, repo);
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

const song = Song(id: 's1', name: 'Two parts', sections: [
  SongSection(name: 'Verse', bars: 8, bpmStart: 100),
  SongSection(name: 'Chorus', bars: 4, bpmStart: 120),
]);

void main() {
  group('navigation', () {
    testWidgets('phone: Metronome, Songs, Drums and More; More lists the rest', (tester) async {
      await pump(tester);
      final bar = find.byKey(const Key('nav-bar'));
      for (final label in ['Metronome', 'Songs', 'Drums', 'More']) {
        expect(find.descendant(of: bar, matching: find.text(label)), findsOneWidget, reason: label);
      }
      for (final label in ['Playlists', 'Settings']) {
        expect(find.descendant(of: bar, matching: find.text(label)), findsNothing, reason: '$label moved to More');
      }
      await tester.tap(find.descendant(of: bar, matching: find.text('More')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('more-playlists')), findsOneWidget);
      expect(find.byKey(const Key('more-settings')), findsOneWidget);
      await tester.tap(find.byKey(const Key('more-settings')));
      await tester.pumpAndSettle();
      expect(find.text('Licences and credits'), findsOneWidget);
      // More stays highlighted while a screen from it is open
      final nb = tester.widget<NavigationBar>(bar);
      expect(nb.selectedIndex, 3);
      await goToTab(tester, 'Drums');
      expect(tester.widget<NavigationBar>(bar).selectedIndex, 2);
      expect(find.text('Drums'), findsWidgets);
    });

    testWidgets('wide window: the rail has every screen', (tester) async {
      await pump(tester, size: const Size(1100, 800));
      final rail = find.byKey(const Key('nav-rail'));
      for (final label in ['Metronome', 'Songs', 'Drums', 'Playlists', 'Settings']) {
        expect(find.descendant(of: rail, matching: find.text(label)), findsOneWidget, reason: label);
      }
      await goToTab(tester, 'Drums');
      expect(find.byKey(const Key('drums-play')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('credits show the drum kit author and licence', (tester) async {
      await pump(tester);
      await goToTab(tester, 'Settings');
      await tapKey(tester, 'credits-tile');
      expect(find.text('Licences and credits'), findsWidgets);
      expect(find.textContaining('Lars Muldjord'), findsOneWidget);
      expect(find.textContaining('Creative Commons Attribution 4.0'), findsOneWidget);
      expect(find.textContaining('CC0'), findsOneWidget, reason: 'the click sounds are listed too');
    });
  });

  group('Drums tab', () {
    testWidgets('starts with one section and a groove, and plays it', (tester) async {
      final r = await pump(tester);
      await goToTab(tester, 'Drums');
      expect(find.text('Verse · 8'), findsOneWidget);
      expect(find.text('Rock - basic'), findsOneWidget);
      // the grid is there: kick, snare and hat rows, 16 steps
      expect(find.byKey(const Key('cell-kick-0')), findsOneWidget);
      expect(find.byKey(const Key('cell-hatClosed-15')), findsOneWidget);
      expect(find.byKey(const Key('cell-tom1-0')), findsNothing, reason: 'toms are behind "More drums"');
      await tapKey(tester, 'grid-more-drums');
      expect(find.byKey(const Key('cell-tom1-0')), findsOneWidget);

      await tapKey(tester, 'drums-play');
      expect(r.engine.running, isTrue);
      expect(r.engine.song.single.bars, 8);
      expect(r.engine.drumsEnabled, isTrue);
      expect(r.engine.loop, isTrue, reason: 'the jam repeats until you stop it');
      expect(find.text('Stop'), findsOneWidget);
      await tapKey(tester, 'drums-play');
      expect(r.engine.running, isFalse);
      expect(r.engine.drumsEnabled, isFalse, reason: 'the live metronome is back, without drums');
    });

    testWidgets('editing a built-in groove saves your own copy; the original stays', (tester) async {
      final r = await pump(tester);
      await goToTab(tester, 'Drums');
      expect(find.byKey(const Key('cell-snare-6')), findsOneWidget);
      await tapKey(tester, 'cell-snare-6'); // off -> normal
      expect(r.grooves.userGrooves, hasLength(1));
      expect(r.grooves.userGrooves.single.name, 'Rock - basic (mine)');
      expect(r.grooves.userGrooves.single.hit(Drum.snare, 6), 2);
      expect(r.grooves.byId('rock-basic')!.hit(Drum.snare, 6), 0, reason: 'the built-in is untouched');
      expect(find.text('Rock - basic (mine)'), findsOneWidget);
      expect(r.engine.drumPreviews.last, (drum: Drum.snare, strength: 2), reason: 'you hear the step you switch on');
      await tapKey(tester, 'cell-snare-6'); // normal -> loud
      await tapKey(tester, 'cell-snare-6'); // loud -> soft
      await tapKey(tester, 'cell-snare-6'); // soft -> off
      expect(r.grooves.userGrooves.single.hit(Drum.snare, 6), 0);
      expect(r.grooves.userGrooves, hasLength(1), reason: 'further edits change the same copy');
      expect((await r.jam.load())!.sections.single.groove, r.grooves.userGrooves.single.id);
    });

    testWidgets('sections: add, pick a groove (sets the meter), bars, fill, remove', (tester) async {
      final r = await pump(tester);
      await goToTab(tester, 'Drums');
      await tapKey(tester, 'jam-add');
      expect(find.text('Verse · 8'), findsNWidgets(2));
      await tapKey(tester, 'jam-groove');
      await tapKey(tester, 'groove-seven-eight');
      expect(find.text('7/8 groove (2+2+3)'), findsOneWidget);
      expect((await r.jam.load())!.sections[1].num, 7);
      expect((await r.jam.load())!.sections[1].den, 8);
      await tapKey(tester, 'jam-bars-plus');
      expect(find.text('Verse · 9'), findsOneWidget);
      await tapKey(tester, 'jam-fill');
      await tapKey(tester, 'groove-fill-toms');
      expect(find.text('Fill - tom roll'), findsOneWidget);
      await tapKey(tester, 'jam-section-0');
      expect(find.text('Rock - basic'), findsOneWidget);
      expect(find.text('Fill - snare run'), findsOneWidget);

      await tapKey(tester, 'drums-play');
      expect(r.engine.song, hasLength(2));
      expect(r.engine.song[1].num, 7);
      expect(r.engine.sectionDrums[1]!.pattern, isNot(-1));
      expect(r.engine.sectionDrums[1]!.fill, isNot(-1));
      await tapKey(tester, 'drums-play');

      await tapKey(tester, 'jam-section-1');
      await tapKey(tester, 'jam-remove');
      expect(find.byKey(const Key('jam-section-1')), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a section can have no groove', (tester) async {
      final r = await pump(tester);
      await goToTab(tester, 'Drums');
      await tapKey(tester, 'jam-groove');
      await tapKey(tester, 'groove-none');
      expect(find.textContaining('this section is silent'), findsOneWidget);
      expect(find.byKey(const Key('cell-kick-0')), findsNothing);
      expect((await r.jam.load())!.sections.single.groove, isNull);
    });

    testWidgets('tempo is the metronome tempo; saving makes a song', (tester) async {
      final r = await pump(tester);
      await goToTab(tester, 'Drums');
      await tapKey(tester, 'jam-bpm-plus');
      expect(find.text('121'), findsOneWidget);
      await tapKey(tester, 'drums-play');
      expect(r.engine.song.single.bpmStart, 121);
      await tapKey(tester, 'drums-play');
      await tapKey(tester, 'jam-save-song');
      await tester.pump();
      final saved = await r.songs.load();
      expect(saved.single.name, 'Drum jam');
      expect(saved.single.sections.single.groove, 'rock-basic');
    });

    testWidgets('the arrangement is remembered', (tester) async {
      final jam = MemoryJamRepository(const Song(id: jamId, name: 'Drum jam', loop: true, sections: [
        SongSection(name: 'Intro', bars: 4, groove: 'half-time'),
        SongSection(name: 'Chorus', bars: 16, groove: 'double-kick', fill: 'fill-double-kick'),
      ]));
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MetronomeApp(
        engine: FakeEngine(),
        library: testLibrary,
        songRepository: MemorySongRepository(),
        grooves: GrooveLibrary(),
        jamRepository: jam,
      ));
      await tester.pumpAndSettle();
      await goToTab(tester, 'Drums');
      expect(find.text('Intro · 4'), findsOneWidget);
      expect(find.text('Chorus · 16'), findsOneWidget);
      expect(find.text('Half-time'), findsOneWidget);
    });

    testWidgets('grid cells are real tappable squares, spread under their beat numbers', (tester) async {
      await pump(tester, size: const Size(1100, 800));
      await goToTab(tester, 'Drums');
      final c0 = tester.getRect(find.byKey(const Key('cell-kick-0')));
      final c4 = tester.getRect(find.byKey(const Key('cell-kick-4')));
      expect(c0.width, greaterThanOrEqualTo(24));
      expect(c0.height, greaterThanOrEqualTo(24));
      expect(c4.left - c0.left, closeTo(c0.width * 4, 0.5), reason: 'beat 2 is four steps along');
    });

    testWidgets('no overflow on a small phone, also with large text', (tester) async {
      await pump(tester, size: const Size(360, 640));
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await goToTab(tester, 'Drums');
      await tapKey(tester, 'grid-more-drums');
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('groove editor', () {
    testWidgets('opens from the Drums tab; steps, grid size, copy and delete', (tester) async {
      final r = await pump(tester);
      await goToTab(tester, 'Drums');
      await tapKey(tester, 'jam-open-groove');
      expect(find.byKey(const Key('groove-name')), findsOneWidget);
      expect(find.text('Built in: change a step and your own copy is saved'), findsOneWidget);
      await tapKey(tester, 'grid-spb-2');
      expect(r.grooves.userGrooves.single.stepsPerBeat, 2);
      expect(r.grooves.userGrooves.single.steps, 8);
      await tapKey(tester, 'groove-beats-plus');
      expect(r.grooves.userGrooves.single.steps, 10);
      await tapKey(tester, 'groove-duplicate');
      expect(r.grooves.userGrooves, hasLength(2));
      await tapKey(tester, 'groove-delete');
      expect(r.grooves.userGrooves, hasLength(1));
    });

    testWidgets('Play loops the groove through the engine', (tester) async {
      final r = await pump(tester);
      await goToTab(tester, 'Drums');
      await tapKey(tester, 'jam-open-groove');
      await tapKey(tester, 'groove-play');
      expect(r.engine.running, isTrue);
      expect(r.engine.song.single.bars, 1);
      expect(r.engine.drumsEnabled, isTrue);
      await tapKey(tester, 'groove-play');
      expect(r.engine.running, isFalse);
    });
  });

  group('song editor: Click | Drums', () {
    Future<Rig> openSection(WidgetTester tester, {Size size = const Size(800, 2400)}) async {
      final r = await pump(tester, songs: const [song], size: size);
      await goToTab(tester, 'Songs');
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await tapKey(tester, 'section-row-0');
      return r;
    }

    testWidgets('the section sheet has a Click | Drums switch; Click is shown first', (tester) async {
      await openSection(tester);
      expect(find.byKey(const Key('section-tabs-0')), findsOneWidget);
      expect(find.byKey(const Key('subdiv-0')), findsOneWidget);
      expect(find.byKey(const Key('countin-0')), findsOneWidget);
      expect(find.byKey(const Key('groove-0')), findsNothing);
      await tester.tap(find.descendant(of: find.byKey(const Key('section-tabs-0')), matching: find.text('Drums')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('groove-0')), findsOneWidget);
      expect(find.byKey(const Key('subdiv-0')), findsNothing);
      // bars, tempo and meter stay on top, shared
      expect(find.byKey(const Key('bars-plus-0')), findsOneWidget);
      expect(find.byKey(const Key('meter-0')), findsOneWidget);
    });

    testWidgets('a groove and a fill are chosen per section and saved with the song', (tester) async {
      final r = await openSection(tester);
      await tester.tap(find.descendant(of: find.byKey(const Key('section-tabs-0')), matching: find.text('Drums')));
      await tester.pumpAndSettle();
      expect(find.text('None'), findsOneWidget);
      expect(find.byKey(const Key('fill-0')), findsNothing, reason: 'a fill needs a groove first');
      await tapKey(tester, 'groove-0');
      await tapKey(tester, 'groove-gallop');
      expect(find.text('Gallop'), findsOneWidget);
      await tapKey(tester, 'fill-0');
      await tapKey(tester, 'groove-fill-snare');
      await tester.pump();
      final s = (await r.songs.load()).single.sections;
      expect(s[0].groove, 'gallop');
      expect(s[0].fill, 'fill-snare');
      expect(s[1].groove, isNull, reason: 'the other section is untouched');
    });

    testWidgets('a groove written for another meter says so and can set the meter', (tester) async {
      final r = await openSection(tester);
      await tester.tap(find.descendant(of: find.byKey(const Key('section-tabs-0')), matching: find.text('Drums')));
      await tester.pumpAndSettle();
      await tapKey(tester, 'groove-0');
      await tapKey(tester, 'groove-five-four');
      expect(find.byKey(const Key('groove-mismatch-0')), findsOneWidget);
      await tapKey(tester, 'groove-use-meter-0');
      expect(find.byKey(const Key('groove-mismatch-0')), findsNothing);
      await tester.pump();
      final s = (await r.songs.load()).single.sections[0];
      expect((s.num, s.den), (5, 4));
    });

    testWidgets('the song gets Click and Drums switches once a section has a groove', (tester) async {
      final r = await pump(tester, songs: const [
        Song(id: 's1', name: 'Two parts', sections: [SongSection(name: 'Verse', bars: 8, groove: 'rock-basic')]),
      ]);
      await goToTab(tester, 'Songs');
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('song-drums')), findsOneWidget);
      expect(find.byKey(const Key('song-click')), findsOneWidget);
      expect(find.byKey(const Key('section-extras-0')), findsOneWidget);
      await tester.tap(find.byKey(const Key('song-click')));
      await tester.pumpAndSettle();
      expect((await r.songs.load()).single.click, isFalse);
      // turning the drums off turns the click back on: never a silent song
      await tester.tap(find.byKey(const Key('song-drums')));
      await tester.pumpAndSettle();
      final s = (await r.songs.load()).single;
      expect(s.drums, isFalse);
      expect(s.click, isTrue);
    });

    testWidgets('a song without grooves shows no Click and Drums switches', (tester) async {
      await pump(tester, songs: const [song]);
      await goToTab(tester, 'Songs');
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('song-drums')), findsNothing);
    });
  });
}
