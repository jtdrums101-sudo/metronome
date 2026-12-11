import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/tuner/mic_permission.dart';
import 'package:metronome_app/tuner/pitch_source.dart';
import 'package:metronome_app/tuner/tuner_settings.dart';
import 'package:metronome_app/tuner/tunings.dart';

import 'controller_test.dart' show testLibrary;
import 'nav_helper.dart';

double pw2(double x) => math.pow(2, x).toDouble();

class Rig {
  Rig(this.tester, this.source, this.perm, this.engine, this.settings);
  final WidgetTester tester;
  final FakePitchSource source;
  final FakeMicrophonePermission perm;
  final FakeEngine engine;
  final MemoryTunerSettingsRepository settings;

  /// Lets the tuner take [ticks] readings (it reads every 40 ms). It needs a dozen to learn
  /// the room, and a few more after a pluck before the note is shown.
  Future<void> listen([int ticks = 12]) async {
    for (var i = 0; i < ticks; i++) {
      await tester.pump(const Duration(milliseconds: 40));
    }
  }

  /// Closes the app so the tuner's timer is gone before the test ends.
  Future<void> finish() async {
    await tester.pumpWidget(const SizedBox());
  }
}

Future<Rig> pump(
  WidgetTester tester, {
  Size size = const Size(400, 900),
  MicAccess access = MicAccess.granted,
  bool enable = true,
  bool openTuner = true,
  TunerSettings initial = const TunerSettings(),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final source = FakePitchSource();
  final perm = FakeMicrophonePermission(access);
  final engine = FakeEngine();
  final settings = MemoryTunerSettingsRepository(initial);
  await tester.pumpWidget(MetronomeApp(
    engine: engine,
    library: testLibrary,
    pitchSource: source,
    microphone: perm,
    tunerSettings: settings,
    enableTuner: enable,
    tunerClock: () => Duration(milliseconds: tester.binding.clock.now().millisecondsSinceEpoch),
  ));
  await tester.pumpAndSettle();
  final rig = Rig(tester, source, perm, engine, settings);
  if (openTuner && enable) {
    await goToTab(tester, 'Tuner');
    await tester.pump();
    await rig.listen(16);
  }
  return rig;
}

String text(WidgetTester tester, String key) => tester.widget<Text>(find.byKey(Key(key))).data ?? '';

void main() {
  testWidgets('there is no Tuner tab unless it is enabled (Windows)', (tester) async {
    final r = await pump(tester, enable: false);
    expect(find.text('Tuner'), findsNothing);
    await tester.tap(find.text('More'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('more-tuner')), findsNothing);
    expect(find.byKey(const Key('more-settings')), findsOneWidget);
    expect(find.byKey(const Key('more-playlists')), findsOneWidget);
    await r.finish();
  });

  testWidgets('opening the tab asks for the microphone and starts listening; leaving stops', (tester) async {
    final r = await pump(tester, openTuner: false);
    expect(r.perm.requests, 0, reason: 'not before the tab is opened');
    expect(r.source.running, isFalse);
    await goToTab(tester, 'Tuner');
    await tester.pump();
    await r.listen(16);
    expect(r.perm.requests, 1);
    expect(r.source.running, isTrue);
    expect(text(tester, 'tuner-hz'), 'Play a string');
    await tester.tap(find.text('Songs'));
    await tester.pump();
    expect(r.source.running, isFalse, reason: 'the microphone is off outside the tuner');
    await goToTab(tester, 'Tuner');
    await tester.pump();
    await r.listen(16);
    expect(r.source.running, isTrue);
    await r.finish();
  });

  testWidgets('opening the tuner stops a running metronome', (tester) async {
    final r = await pump(tester, openTuner: false);
    await tester.tap(find.byKey(const Key('play-button')));
    await tester.pump();
    expect(r.engine.running, isTrue);
    await goToTab(tester, 'Tuner');
    await tester.pump();
    expect(r.engine.running, isFalse, reason: 'its clicks would be heard as the note');
    await r.finish();
  });

  testWidgets('a note slightly sharp: name, frequency, cents and what to do', (tester) async {
    final r = await pump(tester);
    r.source.hear(frequencyOfMidi(40) * pw2(7 / 1200)); // E2, 7 cents sharp
    await r.listen();
    expect(text(tester, 'tuner-note'), 'E2');
    expect(text(tester, 'tuner-hz'), '82.7 Hz');
    expect(text(tester, 'tuner-target'), 'target 82.4 Hz');
    expect(text(tester, 'tuner-cents'), '+7 ¢');
    expect(text(tester, 'tuner-hint'), 'Too high: loosen the string');
    expect(find.byKey(const Key('tuner-gauge')), findsOneWidget);
    await r.finish();
  });

  testWidgets('flat, and in tune', (tester) async {
    final r = await pump(tester);
    r.source.hear(frequencyOfMidi(45) * pw2(-12.5 / 1200));
    await r.listen();
    expect(text(tester, 'tuner-note'), 'A2');
    expect(text(tester, 'tuner-cents'), '−12 ¢');
    expect(text(tester, 'tuner-hint'), 'Too low: tighten the string');
    r.source.hear(frequencyOfMidi(45));
    await r.listen(30); // the display eases to the new pitch over a few readings
    expect(text(tester, 'tuner-cents'), '0 ¢');
    expect(text(tester, 'tuner-hint'), 'In tune');
    await r.finish();
  });

  testWidgets('when the string fades the last reading is held, dimmed and labelled', (tester) async {
    final r = await pump(tester);
    r.source.hear(frequencyOfMidi(45) * pw2(5 / 1200));
    await r.listen();
    expect(text(tester, 'tuner-hint'), 'Too high: loosen the string');
    r.source.silence();
    await r.listen(14); // about half a second of nothing
    expect(text(tester, 'tuner-cents'), '+5 ¢', reason: 'the number stays so it can be read');
    expect(text(tester, 'tuner-hint'), 'Held: pluck again');
    r.source.hear(frequencyOfMidi(45) * pw2(5 / 1200)); // plucked again
    await r.listen(12);
    expect(text(tester, 'tuner-hint'), 'Too high: loosen the string');
    await r.finish();
  });

  testWidgets('a tuning is chosen from the list and remembered', (tester) async {
    final r = await pump(tester);
    expect(text(tester, 'tuning-name'), 'Standard E');
    expect(text(tester, 'tuning-notes'), 'E A D G B E');
    await tester.tap(find.byKey(const Key('tuning-card')));
    await tester.pumpAndSettle();
    expect(find.text('Drop C'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('tuning-7-standard')), 200,
        scrollable: find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first);
    expect(find.text('7-string standard'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const Key('tuning-drop-c')), -200,
        scrollable: find.descendant(of: find.byType(BottomSheet), matching: find.byType(Scrollable)).first);
    await tester.tap(find.byKey(const Key('tuning-drop-c')));
    await tester.pumpAndSettle();
    expect(text(tester, 'tuning-name'), 'Drop C');
    expect(text(tester, 'tuning-notes'), 'C G C F A D');
    r.source.hear(frequencyOfMidi(36)); // C2, exactly
    await r.listen();
    expect(text(tester, 'tuner-note'), 'C2');
    expect(text(tester, 'tuner-cents'), '0 ¢');
    expect(r.settings.settings.tuningId, 'drop-c');
    await r.finish();
  });

  testWidgets('the saved tuning is used when the app starts', (tester) async {
    final r = await pump(tester, initial: const TunerSettings(tuningId: 'drop-d', referenceHz: 442));
    expect(text(tester, 'tuning-name'), 'Drop D');
    expect(find.text('A = 442 Hz'), findsOneWidget);
    await r.finish();
  });

  testWidgets('a string can be locked, and unlocked', (tester) async {
    final r = await pump(tester);
    expect(find.text('Auto: the nearest string is picked. Tap one to lock it.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('string-2')));
    await tester.pump();
    expect(find.text('Locked to this string. Tap it again for auto.'), findsOneWidget);
    r.source.hear(frequencyOfMidi(45)); // A2, but D3 is locked
    await r.listen();
    expect(text(tester, 'tuner-note'), 'D3');
    expect(text(tester, 'tuner-cents'), '−500 ¢');
    await tester.tap(find.byKey(const Key('string-2')));
    await tester.pump();
    await r.listen();
    expect(text(tester, 'tuner-note'), 'A2');
    await r.finish();
  });

  testWidgets('the reference pitch is set in a sheet', (tester) async {
    final r = await pump(tester);
    expect(find.text('A = 440 Hz'), findsOneWidget);
    await tester.tap(find.byKey(const Key('reference-chip')));
    await tester.pumpAndSettle();
    expect(text(tester, 'reference-value'), 'A4 = 440.0 Hz');
    await tester.tap(find.byTooltip('Raise reference pitch'));
    await tester.pump();
    expect(text(tester, 'reference-value'), 'A4 = 440.5 Hz');
    expect(r.settings.settings.referenceHz, 440.5);
    await tester.tap(find.byKey(const Key('reference-reset')));
    await tester.pump();
    expect(text(tester, 'reference-value'), 'A4 = 440.0 Hz');
    await tester.tap(find.byKey(const Key('sheet-done')));
    await tester.pumpAndSettle();
    await r.finish();
  });

  testWidgets('a refused microphone shows what to do, and Allow asks again', (tester) async {
    final r = await pump(tester, access: MicAccess.denied);
    expect(find.byKey(const Key('access-message')), findsOneWidget);
    expect(find.text('Allow microphone'), findsOneWidget);
    expect(find.byKey(const Key('tuner-note')), findsNothing);
    r.perm.result = MicAccess.granted;
    await tester.tap(find.byKey(const Key('access-button')));
    await tester.pump();
    await r.listen(16);
    expect(find.byKey(const Key('tuner-note')), findsOneWidget);
    expect(r.perm.requests, 2);
    await r.finish();
  });

  testWidgets('a permanently refused microphone leads to the settings', (tester) async {
    final r = await pump(tester, access: MicAccess.blocked);
    expect(find.text('Open settings'), findsOneWidget);
    await tester.tap(find.byKey(const Key('access-button')));
    await tester.pump();
    expect(r.perm.settingsOpened, 1);
    await r.finish();
  });

  testWidgets('no input device is explained', (tester) async {
    tester.view.physicalSize = const Size(400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    final source = FakePitchSource()..canStart = false;
    await tester.pumpWidget(MetronomeApp(
        engine: FakeEngine(),
        library: testLibrary,
        pitchSource: source,
        microphone: FakeMicrophonePermission(),
        enableTuner: true));
    await tester.pumpAndSettle();
    await goToTab(tester, 'Tuner');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
    expect(find.textContaining('No microphone'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the gauge zooms in close to the note', (tester) async {
    final r = await pump(tester);
    r.source.hear(frequencyOfMidi(45) * pw2(30 / 1200));
    await r.listen();
    expect(find.text('+50'), findsNothing, reason: 'labels are painted, not widgets');
    expect(tester.widget<CustomPaint>(find.byKey(const Key('tuner-gauge'))).painter, isNotNull);
    r.source.hear(frequencyOfMidi(45) * pw2(2 / 1200));
    await r.listen(30);
    expect(text(tester, 'tuner-cents'), '+2 ¢');
    await r.finish();
  });

  testWidgets('no overflow on a small phone: 7 strings, signal, and the permission card', (tester) async {
    final r = await pump(tester,
        size: const Size(360, 640), initial: const TunerSettings(tuningId: '7-standard'));
    expect(tester.takeException(), isNull);
    r.source.hear(frequencyOfMidi(35) * pw2(-23 / 1200));
    await r.listen();
    expect(tester.takeException(), isNull);
    expect(text(tester, 'tuner-note'), 'B1');
    await tester.drag(find.byType(ListView).hitTestable().first, const Offset(0, -400));
    await tester.pump();
    expect(tester.takeException(), isNull);
    await r.finish();

    final d = await pump(tester, size: const Size(360, 640), access: MicAccess.blocked);
    expect(tester.takeException(), isNull);
    await d.finish();
  });

  testWidgets('landscape: the tuner scrolls from the side margins too', (tester) async {
    final r = await pump(tester, size: const Size(800, 360));
    final pos = tester.state<ScrollableState>(find.byType(Scrollable).hitTestable().first).position;
    await tester.dragFrom(const Offset(20, 200), const Offset(0, -150));
    await tester.pump();
    expect(pos.pixels, greaterThan(0));
    await r.finish();
  });
}
