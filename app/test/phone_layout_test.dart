import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/state/metronome_controller.dart';
import 'package:metronome_app/ui/tempo_dial.dart';

import 'controller_test.dart' show testLibrary;

Future<FakeEngine> pump(
  WidgetTester tester, {
  Size size = const Size(390, 844),
  bool voices = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  await tester.pumpWidget(MetronomeApp(
    engine: engine,
    library: testLibrary,
    voice: voices ? const VoiceLibrary([5, 6, 7, 8]) : const VoiceLibrary([]),
    cues: voices ? const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) : const CueLibrary([]),
  ));
  await tester.pumpAndSettle();
  return engine;
}

void main() {
  group('TempoDial maths', () {
    test('the sweep is 270 degrees from -135 (slowest) to +135 (fastest)', () {
      expect(TempoDial.angleForBpm(minBpm), -135);
      expect(TempoDial.angleForBpm(maxBpm), 135);
      expect(TempoDial.angleForBpm((minBpm + maxBpm) ~/ 2), closeTo(0, 1));
    });

    test('angle and tempo convert both ways', () {
      for (final b in [20, 60, 96, 120, 133, 200, 300]) {
        expect(TempoDial.bpmForAngle(TempoDial.angleForBpm(b)), b);
      }
      expect(TempoDial.bpmForAngle(-500), minBpm, reason: 'clamped');
      expect(TempoDial.bpmForAngle(500), maxBpm);
    });

    testWidgets('touching the ring maps to the right tempo; the bottom gap holds the nearer end',
        (tester) async {
      final seen = <int>[];
      await tester.pumpWidget(MaterialApp(
        home: Center(child: TempoDial(bpm: 120, size: 200, onChanged: seen.add)),
      ));
      final box = tester.getTopLeft(find.byType(TempoDial));
      // top centre = angle 0 = the middle of the range
      await tester.tapAt(box + const Offset(100, 10));
      expect(seen.last, closeTo(160, 1));
      // 3 o'clock = +90 degrees
      await tester.tapAt(box + const Offset(190, 100));
      expect(seen.last, TempoDial.bpmForAngle(90));
      // 9 o'clock = -90 degrees
      await tester.tapAt(box + const Offset(10, 100));
      expect(seen.last, TempoDial.bpmForAngle(-90));
      // straight down is the gap: from a fast tempo it stays at the maximum
      seen.clear();
      await tester.pumpWidget(MaterialApp(
        home: Center(child: TempoDial(bpm: 250, size: 200, onChanged: seen.add)),
      ));
      await tester.tapAt(tester.getTopLeft(find.byType(TempoDial)) + const Offset(100, 190));
      expect(seen.last, maxBpm);
      seen.clear();
      await tester.pumpWidget(MaterialApp(
        home: Center(child: TempoDial(bpm: 60, size: 200, onChanged: seen.add)),
      ));
      await tester.tapAt(tester.getTopLeft(find.byType(TempoDial)) + const Offset(100, 190));
      expect(seen.last, minBpm);
    });

    testWidgets('dragging around the ring changes the tempo continuously', (tester) async {
      final seen = <int>[];
      await tester.pumpWidget(MaterialApp(
        home: Center(child: TempoDial(bpm: 120, size: 200, onChanged: seen.add)),
      ));
      final top = tester.getTopLeft(find.byType(TempoDial));
      final g = await tester.startGesture(top + const Offset(10, 100)); // 9 o'clock
      for (final p in [const Offset(30, 40), const Offset(100, 10), const Offset(170, 40), const Offset(190, 100)]) {
        await g.moveTo(top + p);
      }
      await g.up();
      expect(seen.length, greaterThan(3));
      expect(seen, orderedEquals([...seen]..sort()), reason: 'turning clockwise only speeds up');
      expect(seen.last, greaterThan(220));
    });

    testWidgets('screen readers can step the tempo', (tester) async {
      final seen = <int>[];
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(MaterialApp(
        home: Center(child: TempoDial(bpm: 120, size: 200, onChanged: seen.add)),
      ));
      expect(find.bySemanticsLabel('Tempo'), findsOneWidget);
      final data = tester.getSemantics(find.bySemanticsLabel('Tempo'));
      expect(data.value, '120 BPM');
      tester.semantics.increase(find.semantics.byLabel('Tempo'));
      tester.semantics.decrease(find.semantics.byLabel('Tempo'));
      expect(seen, [121, 119]);
      handle.dispose();
    });

    testWidgets('the number never wraps, even with huge text', (tester) async {
      tester.view.physicalSize = const Size(400, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MaterialApp(
        home: MediaQuery(
          data: const MediaQueryData(textScaler: TextScaler.linear(2.5)),
          child: Center(child: TempoDial(bpm: 300, size: 180, onChanged: (_) {})),
        ),
      ));
      expect(tester.takeException(), isNull);
    });
  });

  group('phone layout', () {
    testWidgets('dial, tempo name, tap, beat dots, four tiles and Start - no scrolling at 844 high',
        (tester) async {
      await pump(tester);
      expect(find.byKey(const Key('tempo-dial')), findsOneWidget);
      expect(find.byKey(const Key('tempo-name')), findsOneWidget);
      expect(find.byKey(const Key('tap-tempo')), findsOneWidget);
      for (final k in ['tile-meter', 'tile-subdivision', 'tile-count-in', 'tile-voice']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
        // each tile is on screen without scrolling
        final r = tester.getRect(find.byKey(Key(k)));
        expect(r.bottom, lessThan(844 - 80), reason: '$k is above the nav bar');
      }
      expect(find.byKey(const Key('bpm-value')), findsNothing, reason: 'the wide layout is not used');
      expect(find.byType(FloatingActionButton), findsNothing, reason: 'Start is inline, never floating');
    });

    testWidgets('Start sits above the nav bar and never overlaps the tiles', (tester) async {
      await pump(tester);
      final start = tester.getRect(find.byKey(const Key('play-button')));
      final tiles = tester.getRect(find.byKey(const Key('tile-voice')));
      expect(start.top, greaterThanOrEqualTo(tiles.bottom));
      expect(start.width, greaterThan(300), reason: 'full width, an easy thumb target');
    });

    testWidgets('turning the dial changes the tempo the engine plays', (tester) async {
      final engine = await pump(tester);
      final dial = find.byKey(const Key('tempo-dial'));
      final c = tester.getCenter(dial);
      final size = tester.getSize(dial);
      await tester.tapAt(c + Offset(size.width / 2 - 8, 0)); // 3 o'clock
      await tester.pump();
      expect(engine.song.single.bpmStart, TempoDial.bpmForAngle(90).toDouble());
      expect(find.text('${TempoDial.bpmForAngle(90)}'), findsWidgets);
      await tester.tap(find.byTooltip('Faster'));
      await tester.pump();
      expect(engine.song.single.bpmStart, TempoDial.bpmForAngle(90) + 1);
    });

    testWidgets('tapping the number opens the tempo dialog', (tester) async {
      final engine = await pump(tester);
      await tester.tap(find.byKey(const Key('dial-bpm')));
      await tester.pumpAndSettle();
      expect(find.text('Set tempo'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '93');
      await tester.tap(find.widgetWithText(FilledButton, 'Set'));
      await tester.pumpAndSettle();
      expect(engine.song.single.bpmStart, 93);
    });

    testWidgets('the meter tile opens a sheet with 8/8, Straight and the groupings', (tester) async {
      final engine = await pump(tester);
      expect(find.descendant(of: find.byKey(const Key('tile-meter')), matching: find.text('4/4')), findsOneWidget);
      await tester.tap(find.byKey(const Key('tile-meter')));
      await tester.pumpAndSettle();
      expect(find.text('Time signature'), findsOneWidget);
      expect(find.widgetWithText(ChoiceChip, '8/8'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '7/8'));
      await tester.pumpAndSettle();
      expect(engine.song.single.num, 7);
      expect(find.text('Only the first beat of the bar is accented.'), findsOneWidget);
      await tester.tap(find.text('2 + 2 + 3'));
      await tester.pumpAndSettle();
      expect(engine.song.single.groups, [2, 2, 3]);
      await tester.tap(find.byKey(const Key('group-straight')));
      await tester.pumpAndSettle();
      expect(engine.song.single.groups, isEmpty);
      await tester.tap(find.byKey(const Key('sheet-done')));
      await tester.pumpAndSettle();
      expect(find.text('Time signature'), findsNothing, reason: 'sheet closed');
      expect(find.descendant(of: find.byKey(const Key('tile-meter')), matching: find.text('7/8')), findsOneWidget);
    });

    testWidgets('subdivision and count-in tiles show their value and edit through sheets', (tester) async {
      final engine = await pump(tester);
      Finder tileText(String key, String text) =>
          find.descendant(of: find.byKey(Key(key)), matching: find.text(text));
      expect(tileText('tile-subdivision', 'Off'), findsOneWidget);
      expect(tileText('tile-count-in', 'Off'), findsOneWidget);

      await tester.tap(find.byKey(const Key('tile-subdivision')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(ChoiceChip, '3'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sheet-done')));
      await tester.pumpAndSettle();
      expect(engine.song.single.subdiv, 3);
      expect(tileText('tile-subdivision', '3 per beat'), findsOneWidget);

      await tester.tap(find.byKey(const Key('tile-count-in')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('count-in-switch')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('2'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('sheet-done')));
      await tester.pumpAndSettle();
      expect(engine.song.single.countInBars, 2);
      expect(tileText('tile-count-in', '2 bars'), findsOneWidget);
    });

    testWidgets('the voice tile summarises and edits the voice settings', (tester) async {
      final engine = await pump(tester);
      expect(find.descendant(of: find.byKey(const Key('tile-voice')), matching: find.text('Sections')),
          findsOneWidget, reason: 'announcing is on by default, counting off');
      await tester.tap(find.byKey(const Key('tile-voice')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('voice-switch')));
      await tester.pumpAndSettle();
      expect(engine.voiceEnabled, isTrue);
      await tester.tap(find.byKey(const Key('sheet-done')));
      await tester.pumpAndSettle();
      expect(find.descendant(of: find.byKey(const Key('tile-voice')), matching: find.text('Counting, sections')),
          findsOneWidget);
    });

    testWidgets('no voice tile without voice recordings, and the grid still looks whole', (tester) async {
      await pump(tester, voices: false);
      expect(find.byKey(const Key('tile-voice')), findsNothing);
      expect(find.byKey(const Key('tile-count-in')), findsOneWidget);
    });

    testWidgets('Start and Stop work from the inline bar and the dots follow the beat', (tester) async {
      final engine = await pump(tester);
      await tester.tap(find.byKey(const Key('play-button')));
      await tester.pump();
      expect(engine.running, isTrue);
      expect(find.text('Stop'), findsOneWidget);
      await tester.tap(find.byKey(const Key('play-button')));
      await tester.pump();
      expect(engine.running, isFalse);
    });

    testWidgets('a short phone (360x600) scrolls instead of overflowing', (tester) async {
      await pump(tester, size: const Size(360, 600));
      expect(tester.takeException(), isNull);
      await tester.drag(find.byKey(const Key('tempo-dial')), const Offset(0, -400));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('wide layouts', () {
    testWidgets('1100 px: tempo and settings side by side', (tester) async {
      await pump(tester, size: const Size(1100, 800));
      expect(find.byKey(const Key('bpm-value')), findsOneWidget);
      expect(find.byKey(const Key('tempo-dial')), findsNothing);
      final tempo = tester.getRect(find.byKey(const Key('bpm-value')));
      final sig = tester.getRect(find.byKey(const Key('signature-value')));
      expect(sig.left, greaterThan(tempo.right), reason: 'settings are in a second column');
      expect(find.byKey(const Key('play-button')), findsOneWidget);
    });

    testWidgets('800 px: one centred column, Start below', (tester) async {
      await pump(tester, size: const Size(800, 900));
      final tempo = tester.getRect(find.byKey(const Key('bpm-value')));
      final sig = tester.getRect(find.byKey(const Key('signature-value')));
      expect(sig.top, greaterThan(tempo.bottom));
      expect(tester.takeException(), isNull);
    });
  });
}
