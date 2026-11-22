import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/metronome_controller.dart';

import 'controller_test.dart' show testLibrary;

const song = Song(id: 's', name: 'Three', sections: [
  SongSection(name: 'Verse', bars: 4, bpmStart: 100),
  SongSection(name: 'Chorus', bars: 4, bpmStart: 120),
  SongSection(name: 'Outro', bars: 2, bpmStart: 90),
]);

void main() {
  group('controller', () {
    late FakeEngine engine;
    late MetronomeController c;
    setUp(() {
      engine = FakeEngine();
      c = MetronomeController(engine, testLibrary);
    });
    tearDown(() => c.dispose());

    test('a normal playthrough starts at the top without forcing a count-in', () {
      c.playSong(song);
      expect(engine.startedAt, isNull);
      expect(engine.song.length, 3);
      expect(engine.song[0].countInBars, 0);
    });

    test('starting from a section asks the engine to count in there', () {
      c.playSong(song, fromSection: 1);
      expect(c.playing, isTrue);
      expect(engine.startedAt, 1);
      expect(engine.song.length, 3, reason: 'the whole song is loaded, so jumping back works');
      c.stop();
      c.playSong(song, fromSection: 99);
      expect(engine.startedAt, 2, reason: 'clamped');
    });

    test('jumping is requested from the engine and shown as pending until it happens', () {
      c.playSong(song);
      c.jumpToSection(2);
      expect(engine.jumpedTo, 2);
      expect(c.pendingSection, 2);
    });

    test('pending clears once the count-in of the target is audible', () async {
      c.playSong(song);
      c.jumpToSection(1);
      expect(c.pendingSection, 1);
      engine.pos = const Position(section: 1, bar: 0, beat: 0, countIn: true);
      await Future<void>.delayed(const Duration(milliseconds: 80));
      expect(c.pendingSection, isNull);
    });

    test('jumping does nothing when no song is playing', () {
      c.jumpToSection(1);
      c.nextSection();
      expect(engine.jumpedTo, isNull);
      c.play(); // live metronome
      c.jumpToSection(1);
      expect(engine.jumpedTo, isNull);
      c.stop();
    });

    test('next and previous section', () async {
      Future<void> at(Position p) async {
        engine.pos = p;
        await Future<void>.delayed(const Duration(milliseconds: 80)); // the controller polls
      }

      c.playSong(song);
      await at(const Position(section: 1, bar: 2, beat: 0));
      c.previousSection();
      expect(engine.jumpedTo, 1, reason: 'mid-section: restart this section');
      c.stop();
      c.playSong(song);
      await at(const Position(section: 1, bar: 0, beat: 1));
      c.previousSection();
      expect(engine.jumpedTo, 0, reason: 'just began: go back one');
      c.nextSection();
      expect(engine.jumpedTo, 1, reason: 'builds on the pending jump');
      c.nextSection();
      expect(engine.jumpedTo, 2);
      c.nextSection();
      expect(engine.jumpedTo, 2, reason: 'no section after the last');
    });

    test('stopping cancels a pending jump', () {
      c.playSong(song);
      c.jumpToSection(2);
      c.stop();
      expect(c.pendingSection, isNull);
    });
  });

  group('screen', () {
    Future<FakeEngine> pump(WidgetTester tester, {Size size = const Size(800, 2000)}) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final engine = FakeEngine();
      await tester.pumpWidget(MetronomeApp(
        engine: engine,
        library: testLibrary,
        songRepository: MemorySongRepository([song]),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Three').first);
      await tester.pumpAndSettle();
      return engine;
    }

    testWidgets('a section can be played from, then jumped between', (tester) async {
      final engine = await pump(tester);
      await tester.tap(find.byKey(const Key('play-section-1')));
      await tester.pump();
      expect(engine.running, isTrue);
      expect(engine.startedAt, 1);
      expect(find.byKey(const Key('next-section')), findsOneWidget);

      await tester.tap(find.byKey(const Key('play-section-2')));
      await tester.pump();
      expect(engine.jumpedTo, 2);
      expect(find.textContaining('Going to section 3'), findsOneWidget);

      await tester.tap(find.byKey(const Key('prev-section')));
      await tester.pump();
      expect(engine.jumpedTo, 1);
      await tester.tap(find.byKey(const Key('song-play'))); // Stop
      await tester.pump();
      expect(find.byKey(const Key('next-section')), findsNothing);
    });

    testWidgets('no overflow on a small phone while playing', (tester) async {
      await pump(tester, size: const Size(360, 640));
      await tester.tap(find.byKey(const Key('play-section-0')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('next-section')));
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.tap(find.byKey(const Key('song-play')));
      await tester.pump();
    });
  });
}
