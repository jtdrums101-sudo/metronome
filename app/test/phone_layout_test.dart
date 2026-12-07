import 'dart:math' as math;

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
    test('the gauge sweeps 270 degrees from slowest to fastest', () {
      expect(TempoDial.angleForBpm(minBpm), -135);
      expect(TempoDial.angleForBpm(maxBpm), 135);
      expect(TempoDial.angleForBpm((minBpm + maxBpm) ~/ 2), closeTo(0, 1));
    });

    test('three full turns span the whole range', () {
      expect(TempoDial.bpmAfterTurn(minBpm.toDouble(), 3 * 360), closeTo(maxBpm, 0.001));
      expect(TempoDial.bpmAfterTurn(maxBpm.toDouble(), -3 * 360), closeTo(minBpm, 0.001));
      expect(TempoDial.bpmAfterTurn(100, 360), closeTo(100 + (maxBpm - minBpm) / 3, 0.001),
          reason: 'one turn is a third of the range');
      expect(TempoDial.bpmPerDegree, lessThan(0.3), reason: 'fine control: well under 1 BPM per degree');
    });

    test('turning stops at the ends without winding up', () {
      expect(TempoDial.bpmAfterTurn(290, 5000), maxBpm);
      expect(TempoDial.bpmAfterTurn(30, -5000), minBpm);
    });

    testWidgets('screen readers can step the tempo', (tester) async {
      final seen = <int>[];
      final handle = tester.ensureSemantics();
      await tester.pumpWidget(MaterialApp(
        home: Center(child: TempoDial(bpm: 120, size: 200, center: const SizedBox(), onChanged: seen.add)),
      ));
      expect(find.bySemanticsLabel('Tempo'), findsOneWidget);
      final data = tester.getSemantics(find.bySemanticsLabel('Tempo'));
      expect(data.value, '120 BPM');
      tester.semantics.increase(find.semantics.byLabel('Tempo'));
      tester.semantics.decrease(find.semantics.byLabel('Tempo'));
      expect(seen, [121, 119]);
      handle.dispose();
    });

    testWidgets('the tempo number never wraps or overflows, even with large text', (tester) async {
      tester.view.physicalSize = const Size(360, 700);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MediaQuery(
        data: const MediaQueryData(size: Size(360, 700), textScaler: TextScaler.linear(1.3)),
        child: MetronomeApp(engine: FakeEngine(), library: testLibrary),
      ));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('dial-bpm')), findsOneWidget);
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

    testWidgets('Start is the button in the middle of the knob, and the tempo sits above it',
        (tester) async {
      await pump(tester);
      final dial = tester.getRect(find.byKey(const Key('tempo-dial')));
      final start = tester.getRect(find.byKey(const Key('play-button')));
      final number = tester.getRect(find.byKey(const Key('dial-bpm')));
      final tiles = tester.getRect(find.byKey(const Key('tile-voice')));
      expect(start.center.dx, closeTo(dial.center.dx, 1));
      expect(start.center.dy, closeTo(dial.center.dy, 1));
      expect(start.width, greaterThan(70), reason: 'a big thumb target');
      expect(number.bottom, lessThanOrEqualTo(dial.top), reason: 'a turning finger cannot cover the tempo');
      expect(dial.bottom, lessThanOrEqualTo(tiles.top), reason: 'the knob never overlaps the tiles');
      expect(find.text('Start'), findsNothing, reason: 'no separate Start bar on the phone');
    });

    testWidgets('turning the dial changes the tempo the engine plays', (tester) async {
      final engine = await pump(tester);
      final dial = find.byKey(const Key('tempo-dial'));
      final c = tester.getCenter(dial);
      final r = tester.getSize(dial).width / 2 - 20;
      // a quarter turn clockwise: from 12 o'clock to 3 o'clock
      final g = await tester.startGesture(c + Offset(0, -r));
      await tester.pump();
      expect(engine.song.single.bpmStart, 120, reason: 'grabbing alone changes nothing');
      for (var i = 1; i <= 9; i++) {
        final a = i * 10 * math.pi / 180;
        await g.moveTo(c + Offset(r * math.sin(a), -r * math.cos(a)));
        await tester.pump();
      }
      await g.up();
      await tester.pump();
      expect(engine.song.single.bpmStart, closeTo(120 + 90 * TempoDial.bpmPerDegree, 1));
      final now = engine.song.single.bpmStart;
      await tester.tap(find.byTooltip('Faster'));
      await tester.pump();
      expect(engine.song.single.bpmStart, now + 1);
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

    testWidgets('Start and Stop work from the button in the knob', (tester) async {
      final engine = await pump(tester);
      await tester.tap(find.byKey(const Key('play-button')));
      await tester.pump();
      expect(engine.running, isTrue);
      expect(find.descendant(of: find.byKey(const Key('play-button')), matching: find.byIcon(Icons.stop)),
          findsOneWidget);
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
      expect(find.byKey(const Key('tempo-dial')), findsOneWidget, reason: 'the same knob as on a phone');
      final tempo = tester.getRect(find.byKey(const Key('bpm-value')));
      final sig = tester.getRect(find.byKey(const Key('signature-value')));
      expect(sig.left, greaterThan(tempo.right), reason: 'settings are in a second column');
      expect(find.byKey(const Key('play-button')), findsOneWidget);
      // nothing lost: tap tempo, slower and faster, the beat dots, every setting card
      expect(find.byKey(const Key('tap-tempo')), findsOneWidget);
      expect(find.byTooltip('Slower'), findsOneWidget);
      expect(find.byTooltip('Faster'), findsOneWidget);
      for (final k in ['signature-value', 'count-in-switch']) {
        expect(find.byKey(Key(k)), findsOneWidget, reason: k);
      }
      expect(find.text('Subdivision'), findsOneWidget);
      // Slower, Tap and Faster sit centred under the dial: Tap on its vertical axis
      final axis = tester.getCenter(find.byKey(const Key('tempo-dial'))).dx;
      expect(tester.getCenter(find.byKey(const Key('tap-tempo'))).dx, closeTo(axis, 0.5));
      final slower = tester.getCenter(find.byTooltip('Slower')).dx;
      final faster = tester.getCenter(find.byTooltip('Faster')).dx;
      expect(axis - slower, closeTo(faster - axis, 0.5), reason: 'the two buttons are symmetric about the axis');
      expect(tester.getCenter(find.byKey(const Key('bpm-value'))).dx, closeTo(axis, 0.5));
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
