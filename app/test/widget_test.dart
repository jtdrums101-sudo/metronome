import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';

import 'controller_test.dart' show testLibrary;

Future<FakeEngine> pumpApp(WidgetTester tester) async {
  tester.view.physicalSize = const Size(900, 1800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  await tester.pumpWidget(MetronomeApp(engine: engine, library: testLibrary));
  return engine;
}

void main() {
  testWidgets('shows tempo and starts/stops the engine', (tester) async {
    final engine = await pumpApp(tester);
    expect(find.byKey(const Key('bpm-value')), findsOneWidget);
    expect(find.text('120'), findsOneWidget);

    await tester.tap(find.byKey(const Key('play-button')));
    await tester.pump();
    expect(engine.running, isTrue);
    expect(find.byIcon(Icons.stop), findsOneWidget, reason: 'the button shows Stop');

    await tester.tap(find.byKey(const Key('play-button')));
    await tester.pump();
    expect(engine.running, isFalse);
    expect(find.byIcon(Icons.play_arrow), findsOneWidget, reason: 'and Start again');
  });

  testWidgets('time signature presets and grouping chips update the engine', (
    tester,
  ) async {
    final engine = await pumpApp(tester);
    await tester.tap(find.widgetWithText(ChoiceChip, '7/8'));
    await tester.pump();
    expect(find.text('7/8'), findsWidgets);
    expect(engine.song.single.num, 7);
    expect(engine.song.single.den, 8);
    expect(
      engine.song.single.groups,
      isEmpty,
      reason: 'straight unless a grouping is picked',
    );
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('group-straight')))
          .selected,
      isTrue,
    );
    expect(find.text('2 + 2 + 3'), findsOneWidget);

    await tester.tap(find.text('3 + 2 + 2'));
    await tester.pump();
    expect(engine.song.single.groups, [3, 2, 2]);
    expect(
      tester
          .widget<ChoiceChip>(find.byKey(const Key('group-straight')))
          .selected,
      isFalse,
    );

    await tester.tap(find.byKey(const Key('group-straight')));
    await tester.pump();
    expect(engine.song.single.groups, isEmpty);

    // 8/8 is one of the suggested signatures
    await tester.tap(find.widgetWithText(ChoiceChip, '8/8'));
    await tester.pump();
    expect(engine.song.single.num, 8);
    expect(engine.song.single.den, 8);
    expect(engine.song.single.groups, isEmpty);
    expect(
      find.text('3 + 3 + 2'),
      findsOneWidget,
      reason: 'groupings are offered for 8/8 too',
    );

    // 6/8 and 8/8 offer a grouping too, and also start straight
    await tester.tap(find.widgetWithText(ChoiceChip, '6/8'));
    await tester.pump();
    expect(find.text('3 + 3'), findsOneWidget);
    expect(find.byKey(const Key('group-straight')), findsOneWidget);
    expect(engine.song.single.groups, isEmpty);
  });

  testWidgets('count-in switch enables the count-in bars', (tester) async {
    final engine = await pumpApp(tester);
    expect(engine.song.single.countInBars, 0);
    await tester.tap(find.byKey(const Key('count-in-switch')));
    await tester.pump();
    expect(engine.song.single.countInBars, 1);
  });

  testWidgets('tapping the + button raises the tempo', (tester) async {
    final engine = await pumpApp(tester);
    final plus = find.byTooltip('Faster');
    final g = await tester.startGesture(tester.getCenter(plus));
    await g.up();
    await tester.pump();
    expect(engine.song.single.bpmStart, 121);
  });

  testWidgets('voice card switches the voice on and lets the click be muted', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final engine = FakeEngine();
    await tester.pumpWidget(
      MetronomeApp(
        engine: engine,
        library: testLibrary,
        voice: const VoiceLibrary([5, 6, 7, 8]),
      ),
    );
    expect(find.text('Count the beats'), findsOneWidget);
    expect(
      find.text('Announce song sections'),
      findsNothing,
      reason: 'no cue recordings in this test',
    );
    expect(engine.voiceEnabled, isFalse);
    await tester.tap(find.byKey(const Key('voice-switch')));
    await tester.pump();
    expect(engine.voiceEnabled, isTrue);
    expect(find.byKey(const Key('count-in-only-switch')), findsOneWidget);
    await tester.tap(find.byKey(const Key('count-in-only-switch')));
    await tester.pump();
    expect(engine.voiceCountInOnly, isTrue);
    await tester.tap(find.byKey(const Key('click-switch')));
    await tester.pump();
    expect(engine.voiceMuteClick, isTrue);
    await tester.tap(find.byKey(const Key('voice-preview')));
    expect(engine.voicePreviews, [0]);
  });

  testWidgets('cues switch announces sections and controls the engine', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(900, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final engine = FakeEngine();
    await tester.pumpWidget(
      MetronomeApp(
        engine: engine,
        library: testLibrary,
        cues: const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
      ),
    );
    expect(find.text('Announce song sections'), findsOneWidget);
    expect(
      find.text('Count the beats'),
      findsNothing,
      reason: 'no counting voice available',
    );
    expect(engine.cuesEnabled, isTrue, reason: 'on by default');
    await tester.tap(find.byKey(const Key('cues-switch')));
    await tester.pump();
    expect(engine.cuesEnabled, isFalse);
    await tester.tap(find.byKey(const Key('cues-switch')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('voice-preview')));
    expect(engine.cuePreviews, [CueWord.chorus]);
  });

  testWidgets('voice card is hidden when no voice recordings are available', (
    tester,
  ) async {
    await pumpApp(tester);
    expect(find.text('Count the beats'), findsNothing);
    expect(find.text('Announce song sections'), findsNothing);
  });

  testWidgets(
    'no layout overflow on a small phone (360x640), every tab and a 12/8 meter',
    (tester) async {
      tester.view.physicalSize = const Size(360, 640);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MetronomeApp(
          engine: FakeEngine(),
          library: testLibrary,
          voice: const VoiceLibrary([5, 6, 7, 8]),
        ),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'phone main screen');
      // the meter lives in a sheet on the phone
      await tester.tap(find.byKey(const Key('tile-meter')));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'meter sheet');
      final chip = find.widgetWithText(ChoiceChip, '12/8');
      await tester.ensureVisible(chip);
      await tester.tap(chip);
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'after selecting 12/8');
      await tester.tap(find.byKey(const Key('sheet-done')));
      await tester.pumpAndSettle();
      expect(
        find.descendant(
          of: find.byKey(const Key('tile-meter')),
          matching: find.text('12/8'),
        ),
        findsOneWidget,
      );
      for (final tab in ['Songs', 'Playlists', 'Settings', 'Metronome']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: 'tab $tab');
        // lists build lazily: scroll to the very bottom so every card is laid out
        final lists = find.byType(ListView);
        if (lists.evaluate().isNotEmpty) {
          await tester.drag(lists.hitTestable().first, const Offset(0, -5000));
          await tester.pumpAndSettle();
          expect(tester.takeException(), isNull, reason: 'bottom of $tab');
        }
      }
    },
  );

  testWidgets('sounds tab previews a role and edits its pitch', (tester) async {
    final engine = await pumpApp(tester);
    await tester.tap(find.text('Settings'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('preview-accent')));
    expect(engine.previews, [SoundRole.accent]);

    expect(find.text('Count-in accent'), findsOneWidget);
    expect(
      find.textContaining('-4 st'),
      findsOneWidget,
      reason: 'shown in the Beat row',
    );
  });
}
