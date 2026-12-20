import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/analysis/beat_analysis.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;
import 'nav_helper.dart';

BeatAnalysis ramp({double b0 = 118, double b1 = 142, int bars = 48, int per = 4, bool accents = true}) {
  final t = <double>[];
  var now = 1.0;
  final total = bars * per;
  for (var k = 0; k < total; k++) {
    t.add(now);
    now += 60 / (b0 + (b1 - b0) * k / total);
  }
  t.add(now);
  return BeatAnalysis(
    duration: now + 1,
    times: t,
    strengths: [for (var i = 0; i < t.length; i++) accents && i % per == 0 ? 0.95 : 0.5],
    confidence: 0.9,
  );
}

class Rig {
  Rig(this.engine, this.analyzer, this.repo);
  final FakeEngine engine;
  final FakeAudioAnalyzer analyzer;
  final MemorySongRepository repo;
}

Future<Rig> pump(
  WidgetTester tester, {
  FakeAudioAnalyzer? analyzer,
  Size size = const Size(800, 2400),
  String? Function()? picks,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  final a = analyzer ?? FakeAudioAnalyzer(result: ramp());
  final repo = MemorySongRepository();
  var n = 0;
  await tester.pumpWidget(MetronomeApp(
    engine: engine,
    library: testLibrary,
    songRepository: repo,
    analyzer: a,
    audioPicker: () async => picks != null ? picks() : '/music/My Song click.wav${n++ == 0 ? '' : ''}',
  ));
  await tester.pumpAndSettle();
  return Rig(engine, a, repo);
}

Future<void> tapKey(WidgetTester tester, String key) async {
  final f = find.byKey(Key(key));
  await tester.ensureVisible(f);
  await tester.tap(f);
  await tester.pumpAndSettle();
}

Future<void> openPage(WidgetTester tester) async {
  await goToTab(tester, 'Songs');
  final fab = find.byType(FloatingActionButton);
  await tester.tap(fab.evaluate().isNotEmpty ? fab : find.byKey(const Key('new-song')));
  await tester.pumpAndSettle();
  await tester.ensureVisible(find.byKey(const Key('new-audio')));
  await tester.tap(find.byKey(const Key('new-audio')));
  await tester.pumpAndSettle();
}

Future<void> analyse(WidgetTester tester) async {
  await tapKey(tester, 'audio-choose');
  await tapKey(tester, 'audio-analyse');
}

void main() {
  testWidgets('New song offers From audio', (tester) async {
    await pump(tester);
    await openPage(tester);
    expect(find.text('Song from audio'), findsOneWidget);
    expect(find.byKey(const Key('audio-mode')), findsOneWidget);
    expect(find.text('No file chosen'), findsOneWidget);
    expect(find.byKey(const Key('audio-create')), findsNothing, reason: 'nothing to create yet');
  });

  testWidgets('a click track becomes a song with the ramp in it', (tester) async {
    final r = await pump(tester);
    await openPage(tester);
    await analyse(tester);
    expect(r.analyzer.calls.single.$2, AnalysisMode.click);
    expect(find.text('My Song click.wav'), findsOneWidget);
    expect(find.byKey(const Key('audio-summary')), findsOneWidget);
    expect(find.textContaining('48 bars'), findsWidgets);
    expect(find.textContaining('118–142 BPM'), findsOneWidget);
    expect(find.textContaining('The tempo changes through the song'), findsOneWidget);
    expect(find.text('48 bars · 118 → 142 BPM'), findsOneWidget);
    expect(find.byType(CustomPaint), findsWidgets);
    expect(tester.widget<TextField>(find.byKey(const Key('audio-name'))).controller!.text, 'My Song click');
    await tapKey(tester, 'audio-create');
    final songs = await r.repo.load();
    expect(songs, hasLength(1));
    expect(songs.single.name, 'My Song click');
    expect(songs.single.sections.single.bpmStart, closeTo(118, 0.5));
    expect(songs.single.sections.single.bpmEnd, closeTo(142, 0.7));
    expect(songs.single.sections.single.bars, 48);
    expect(find.text('Song from audio'), findsNothing, reason: 'back on the songs screen, song opened');
  });

  testWidgets('sections can be renamed and the song name changed before creating', (tester) async {
    final r = await pump(tester, analyzer: FakeAudioAnalyzer(result: ramp(b0: 100, b1: 100, bars: 16)));
    await openPage(tester);
    await analyse(tester);
    await tester.enterText(find.byKey(const Key('audio-section-0-1')), 'Whole song');
    await tester.enterText(find.byKey(const Key('audio-name')), 'Setlist 4');
    await tapKey(tester, 'audio-create');
    final s = (await r.repo.load()).single;
    expect(s.name, 'Setlist 4');
    expect(s.sections.single.name, 'Whole song');
  });

  testWidgets('adjusting the beats per bar, the first beat and halving re-plans at once', (tester) async {
    await pump(tester, analyzer: FakeAudioAnalyzer(result: ramp(b0: 120, b1: 120, bars: 32, accents: false)));
    await openPage(tester);
    await analyse(tester);
    expect(find.textContaining('guess'), findsWidgets, reason: 'no accents: the bar length is a guess');
    expect(tester.widget<Text>(find.byKey(const Key('audio-bar-value'))).data, '4');
    await tapKey(tester, 'audio-bar-minus');
    expect(tester.widget<Text>(find.byKey(const Key('audio-bar-value'))).data, '3');
    expect(find.textContaining('43 bars'), findsWidgets);
    await tapKey(tester, 'audio-shift-plus');
    expect(tester.widget<Text>(find.byKey(const Key('audio-shift-value'))).data, '2');
    await tester.tap(find.descendant(of: find.byKey(const Key('audio-scale')), matching: find.text('Halve')));
    await tester.pumpAndSettle();
    expect(find.textContaining('60 BPM'), findsWidgets);
    await tester.tap(find.descendant(of: find.byKey(const Key('audio-ticks')), matching: find.text('2')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });

  testWidgets('full mix mode: no ticks control, says the bar is a guess, uses the song itself for sections', (tester) async {
    final r = await pump(tester, analyzer: FakeAudioAnalyzer(result: ramp(accents: false)));
    await openPage(tester);
    await tester.tap(find.descendant(of: find.byKey(const Key('audio-mode')), matching: find.text('Full mix')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('audio-choose-sound')), findsNothing);
    await analyse(tester);
    expect(r.analyzer.calls.single.$2, AnalysisMode.mix);
    expect(find.byKey(const Key('audio-ticks')), findsNothing);
    expect(find.textContaining('a guess from a full mix'), findsOneWidget);
  });

  testWidgets('click mode with the song audio added asks for its features', (tester) async {
    final r = await pump(tester);
    await openPage(tester);
    await tapKey(tester, 'audio-choose-sound');
    expect(find.text('/music/My Song click.wav'.split('/').last), findsWidgets);
    await analyse(tester);
    expect(find.byKey(const Key('audio-summary')), findsOneWidget);
    expect(r.analyzer.calls, hasLength(1));
  });

  testWidgets('a file that cannot be used shows the reason and keeps the page usable', (tester) async {
    await pump(tester, analyzer: FakeAudioAnalyzer(error: "This file can't be read. Use a WAV, FLAC or MP3 file."));
    await openPage(tester);
    await analyse(tester);
    expect(find.byKey(const Key('audio-error')), findsOneWidget);
    expect(find.textContaining('WAV, FLAC or MP3'), findsWidgets);
    expect(find.byKey(const Key('audio-create')), findsNothing);
    expect(tester.widget<FilledButton>(find.byKey(const Key('audio-analyse'))).onPressed, isNotNull);
  });

  testWidgets('too few beats say so instead of making an empty song', (tester) async {
    await pump(tester, analyzer: FakeAudioAnalyzer(result: const BeatAnalysis(duration: 5, times: [1, 1.5, 2, 2.5, 3], strengths: [1, 1, 1, 1, 1], confidence: 0.9)));
    await openPage(tester);
    await analyse(tester);
    expect(find.textContaining("isn't enough"), findsOneWidget);
    expect(find.byKey(const Key('audio-create')), findsNothing);
  });

  testWidgets('Play the click plays the planned song, with the glide, and stops', (tester) async {
    final r = await pump(tester);
    await openPage(tester);
    await analyse(tester);
    await tapKey(tester, 'audio-preview');
    expect(r.engine.running, isTrue);
    expect(r.engine.song.single.bpmStart, closeTo(118, 0.5));
    expect(r.engine.song.single.bpmEnd, closeTo(142, 0.7));
    expect(find.text('Stop'), findsOneWidget);
    await tapKey(tester, 'audio-preview');
    expect(r.engine.running, isFalse);
  });

  testWidgets('leaving the page stops a preview', (tester) async {
    final r = await pump(tester);
    await openPage(tester);
    await analyse(tester);
    await tapKey(tester, 'audio-preview');
    expect(r.engine.running, isTrue);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(r.engine.running, isFalse);
  });

  testWidgets('Detail: a wobbly recording becomes fewer sections as it is simplified', (tester) async {
    // tempo wanders 120 -> 130 -> 120 -> 130 in 12-bar waves
    final times = <double>[];
    var now = 1.0;
    for (var k = 0; k < 4 * 12 * 6; k++) {
      times.add(now);
      now += 60 / (125 + 5 * math.sin(k / 24 * math.pi));
    }
    await pump(tester, analyzer: FakeAudioAnalyzer(result: BeatAnalysis(
      duration: now + 1, times: times, strengths: List.filled(times.length, 0.5), confidence: 0.8)));
    await openPage(tester);
    await tester.tap(find.descendant(of: find.byKey(const Key('audio-mode')), matching: find.text('Full mix')));
    await tester.pumpAndSettle();
    await analyse(tester);
    int sections() => find.byWidgetPredicate((w) => w.key is ValueKey<String> && RegExp(r'^audio-section-info-\d+$').hasMatch((w.key as ValueKey<String>).value)).evaluate().length;
    await tester.tap(find.descendant(of: find.byKey(const Key('audio-detail')), matching: find.text('Exact')));
    await tester.pumpAndSettle();
    final exact = sections();
    await tester.tap(find.descendant(of: find.byKey(const Key('audio-detail')), matching: find.text('Simple')));
    await tester.pumpAndSettle();
    expect(sections(), lessThan(exact));
    expect(sections(), greaterThanOrEqualTo(1));
  });

  testWidgets('Steady makes every section one fixed tempo', (tester) async {
    await pump(tester, analyzer: FakeAudioAnalyzer(result: ramp()));
    await openPage(tester);
    await analyse(tester);
    expect(find.textContaining('118 → 142'), findsWidgets);
    await tester.tap(find.descendant(of: find.byKey(const Key('audio-detail')), matching: find.text('Steady')));
    await tester.pumpAndSettle();
    expect(find.textContaining('→'), findsNothing, reason: 'no glides in Steady');
    expect(tester.takeException(), isNull);
  });

  for (final size in [const Size(360, 640), const Size(1100, 800)]) {
    testWidgets('fits $size with big text', (tester) async {
      await pump(tester, size: size);
      tester.platformDispatcher.textScaleFactorTestValue = 2.0;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      await openPage(tester);
      await analyse(tester);
      await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  }
}
