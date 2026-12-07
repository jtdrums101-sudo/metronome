import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';

import 'controller_test.dart' show testLibrary;

Future<FakeEngine> open(WidgetTester tester, {bool voices = true, Size size = const Size(390, 844)}) async {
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
  await tester.tap(find.text('Settings'));
  await tester.pumpAndSettle();
  return engine;
}

void main() {
  testWidgets('five plain rows with their sound and settings in one line', (tester) async {
    await open(tester);
    for (final r in SoundRole.values) {
      expect(find.byKey(Key('row-${r.name}')), findsOneWidget, reason: r.label);
    }
    // the sliders live in the sheet, not on the page
    expect(find.byType(Slider), findsNothing);
    expect(find.text('Woodblock · -4 st'), findsOneWidget, reason: 'Beat: sound and pitch');
    expect(find.text('Cowbell'), findsWidgets);
    expect(find.text('Click sounds'), findsOneWidget);
  });

  testWidgets('the speaker plays a preview without opening the sheet', (tester) async {
    final engine = await open(tester);
    await tester.tap(find.byKey(const Key('preview-countInAccent')));
    await tester.pump();
    expect(engine.previews, [SoundRole.countInAccent]);
    expect(find.byType(Slider), findsNothing);
  });

  testWidgets('tapping a row opens a sheet with sound, pitch, decay and volume', (tester) async {
    final engine = await open(tester);
    await tester.tap(find.byKey(const Key('row-accent')));
    await tester.pumpAndSettle();
    expect(find.text('First beat of every bar'), findsOneWidget);
    for (final l in ['Pitch', 'Decay', 'Volume']) {
      expect(find.text(l), findsOneWidget, reason: l);
    }
    expect(find.byType(Slider), findsNWidgets(3));
    expect(find.text('Natural'), findsOneWidget);

    // drag the pitch slider up: the engine hears the new pitch and a preview plays
    final before = engine.roles[SoundRole.accent]!.semitones;
    await tester.drag(find.byType(Slider).first, const Offset(60, 0));
    await tester.pumpAndSettle();
    expect(engine.roles[SoundRole.accent]!.semitones, greaterThan(before));
    expect(engine.previews, contains(SoundRole.accent), reason: 'previewed when you let go');

    // decay: all the way left is the driest, 10 ms
    await tester.drag(find.byKey(const Key('decay-accent')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(engine.roles[SoundRole.accent]!.decayMs, closeTo(10, 0.5));
    expect(find.text('10 ms'), findsOneWidget);
  });

  testWidgets('Reset in the sheet restores the defaults; Done closes it and the row updates',
      (tester) async {
    final engine = await open(tester);
    await tester.tap(find.byKey(const Key('row-beat')));
    await tester.pumpAndSettle();
    await tester.drag(find.byKey(const Key('decay-beat')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    expect(engine.roles[SoundRole.beat]!.decayMs, greaterThan(0));
    await tester.tap(find.byKey(const Key('reset-role')));
    await tester.pumpAndSettle();
    expect(engine.roles[SoundRole.beat]!.decayMs, 0);
    await tester.drag(find.byKey(const Key('decay-beat')), const Offset(-600, 0));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheet-done')));
    await tester.pumpAndSettle();
    expect(find.byType(Slider), findsNothing, reason: 'sheet closed');
    expect(find.textContaining('decay 10 ms'), findsOneWidget, reason: 'the row shows the change');
  });

  testWidgets('the sheet has its own preview button', (tester) async {
    final engine = await open(tester);
    await tester.tap(find.byKey(const Key('row-sub')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('sheet-preview')));
    expect(engine.previews, [SoundRole.sub]);
  });

  testWidgets('choosing a different sound from the list', (tester) async {
    final engine = await open(tester);
    await tester.tap(find.byKey(const Key('row-beat')));
    await tester.pumpAndSettle();
    await tester.tap(find.byType(DropdownMenu<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Claves').last);
    await tester.pumpAndSettle();
    expect(engine.roles[SoundRole.beat]!.soundId, 2);
    expect(engine.previews, contains(SoundRole.beat));
  });

  testWidgets('the voice row opens the voice settings and shows what is on', (tester) async {
    final engine = await open(tester);
    expect(find.text('On: sections'), findsOneWidget, reason: 'announcing is on by default');
    await tester.tap(find.byKey(const Key('voice-row')));
    await tester.pumpAndSettle();
    expect(find.text('Count the beats'), findsOneWidget);
    await tester.tap(find.byKey(const Key('voice-switch')));
    await tester.pumpAndSettle();
    expect(engine.voiceEnabled, isTrue);
    await tester.tap(find.byKey(const Key('sheet-done')));
    await tester.pumpAndSettle();
    expect(find.text('On: counting, sections'), findsOneWidget);
  });

  testWidgets('no voice row without voice recordings', (tester) async {
    await open(tester, voices: false);
    expect(find.byKey(const Key('voice-row')), findsNothing);
    expect(find.byKey(const Key('row-accent')), findsOneWidget);
  });

  testWidgets('fits a short phone (360x600) all the way down', (tester) async {
    await open(tester, size: const Size(360, 600));
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('row-countInBeat')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'sheet on a short phone');
  });
}
