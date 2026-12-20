// How closely the planned song follows awkward tempo shapes: the played click is compared with
// the audio's own beat times (what matters when you play along).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/analysis/beat_analysis.dart';
import 'package:metronome_app/analysis/tempo_plan.dart';

import 'audio_analysis_test.dart' show wav;

List<double> beatsFrom(double Function(double) bpm, double total) {
  final t = <double>[];
  var now = 1.0;
  while (now < total) {
    t.add(now);
    now += 60 / bpm(now - 1.0);
  }
  return t;
}

BeatAnalysis asAnalysis(List<double> t) => BeatAnalysis(
      duration: t.last + 1,
      times: t,
      strengths: [for (var i = 0; i < t.length; i++) i % 4 == 0 ? 0.95 : 0.5],
      confidence: 1,
    );

/// Plays the plan back (sections glide linearly per beat, one after another) and returns the
/// largest distance from the audio's beats, in milliseconds.
double playbackDrift(TempoPlan p, List<double> truth) {
  var now = p.barStart.first;
  var worst = 0.0;
  var k = 0;
  for (final s in p.sections) {
    final n = s.bars * 4;
    for (var j = 0; j < n && k < truth.length; j++) {
      worst = math.max(worst, (now - truth[k]).abs());
      now += 60 / (s.bpmStart + (s.bpmEnd - s.bpmStart) * j / n);
      k++;
    }
  }
  return worst * 1000;
}

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

void main() {
  const pi = math.pi;
  final shapes = <String, ({double Function(double) bpm, double total, double driftMs, int maxSections})>{
    'steady': (bpm: (t) => 120.0, total: 120, driftMs: 1, maxSections: 1),
    'long ramp 118 to 142 over 3 minutes': (bpm: (t) => 118 + 24 * math.min(1, t / 180), total: 200, driftMs: 15, maxSections: 4),
    'fast ramp 80 to 160 in 20 s': (bpm: (t) => t < 20 ? 80 + 4 * t : 160.0, total: 80, driftMs: 15, maxSections: 5),
    'oscillating 10% over 30 s': (bpm: (t) => 120 * (1 + 0.10 * math.sin(2 * pi * t / 30)), total: 120, driftMs: 15, maxSections: 20),
    'oscillating 8% over 8 s': (bpm: (t) => 120 * (1 + 0.08 * math.sin(2 * pi * t / 8)), total: 90, driftMs: 15, maxSections: 28),
    'speed up then slow down': (bpm: (t) => t < 60 ? 100 + 50 * t / 60 : 150 - 50 * (t - 60) / 60, total: 130, driftMs: 15, maxSections: 6),
    'staircase, 6 BPM every 12 s': (bpm: (t) => 100.0 + 6 * (t / 12).floor(), total: 96, driftMs: 15, maxSections: 14),
    // a jump in the middle of a bar cannot be written with whole bars: that bar is off by tens of ms
    'jump from 100 to 130 mid-bar': (bpm: (t) => t < 40 ? 100.0 : 130.0, total: 80, driftMs: 60, maxSections: 4),
  };

  group('click track beats to plan', () {
    for (final e in shapes.entries) {
      test(e.key, () {
        final truth = beatsFrom(e.value.bpm, e.value.total);
        final p = buildPlan(asAnalysis(truth));
        expect(p.sections.length, lessThanOrEqualTo(e.value.maxSections), reason: '${p.sections.length} sections');
        expect(playbackDrift(p, truth), lessThanOrEqualTo(e.value.driftMs));
        expect(p.maxDriftMs, lessThanOrEqualTo(e.value.driftMs + 1), reason: 'the plan reports its own drift');
      });
    }
  });

  group('full mix beats with human timing wobble', () {
    test('10 ms of random wobble on a steady song stays one section', () {
      final rnd = math.Random(8);
      double gauss() => (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) * 2 * 0.01;
      final truth = beatsFrom((t) => 120.0, 100);
      final wob = [for (final t in truth) t + gauss()];
      final p = buildPlan(asAnalysis(wob), mode: AnalysisMode.mix);
      expect(p.sections.length, lessThanOrEqualTo(2));
      expect(playbackDrift(p, wob), lessThan(70));
    });

    test('wobble on top of a ramp is still followed as a ramp', () {
      final rnd = math.Random(9);
      double gauss() => (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) * 2 * 0.01;
      final truth = beatsFrom((t) => 100 + 30 * math.min(1, t / 120), 140);
      final wob = [for (final t in truth) t + gauss()];
      final p = buildPlan(asAnalysis(wob), mode: AnalysisMode.mix);
      expect(p.sections.length, lessThanOrEqualTo(4));
      expect(p.sections.first.bpmStart, closeTo(100, 6));
      expect(p.sections.last.bpmEnd, closeTo(130, 6));
      expect(playbackDrift(p, truth), lessThan(120), reason: 'within the Balanced tolerance');
    });
  });

  group('wobble in a full mix is not a tempo change', () {
    // a band speeding up and slowing down by a few percent every few bars, on a steady song
    for (final e in {'4% every 3 bars': 12.0, '3% every 2 bars': 8.0, '5% every 6 bars': 24.0}.entries) {
      test('${e.key} stays one or two sections at the default detail', () {
        final pct = double.parse(e.key.split('%').first) / 100;
        final period = e.value;
        final t = <double>[];
        var now = 1.0;
        for (var k = 0; k < 4 * 70; k++) {
          t.add(now);
          now += 60 / (120 * (1 + pct * math.sin(2 * math.pi * k / period)));
        }
        final p = buildPlan(asAnalysis(t), mode: AnalysisMode.mix, options: const PlanOptions(driftMs: 120));
        expect(p.sections.length, lessThanOrEqualTo(2), reason: '${p.sections.length} sections');
      });
    }

    test('a real change of tempo is still found under the wobble', () {
      final rnd = math.Random(3);
      final t = <double>[];
      var now = 1.0;
      for (var k = 0; k < 4 * 80; k++) {
        t.add(now);
        final base = k < 4 * 40 ? 100.0 : 124.0;
        now += 60 / (base * (1 + 0.03 * math.sin(2 * math.pi * k / 10) + (rnd.nextDouble() - 0.5) * 0.02));
      }
      final p = buildPlan(asAnalysis(t), mode: AnalysisMode.mix, options: const PlanOptions(driftMs: 120));
      expect(p.sections.length, inInclusiveRange(2, 4));
      expect(p.sections.first.bpmStart, closeTo(100, 4));
      expect(p.sections.last.bpmEnd, closeTo(124, 4));
    });
  });

  group('Steady: one fixed tempo for a live song', () {
    test('a band wandering 134 to 148 around 140 gives one section at about 140', () {
      final rnd = math.Random(14);
      final t = <double>[];
      var now = 1.0;
      var bpm = 140.0;
      for (var k = 0; k < 4 * 90; k++) {
        t.add(now);
        bpm += (140 - bpm) * 0.08 + (rnd.nextDouble() - 0.5) * 5; // wanders, pulled back to 140
        now += 60 / bpm.clamp(128.0, 152.0);
      }
      final p = buildPlan(asAnalysis(t), mode: AnalysisMode.mix, options: const PlanOptions(steady: true));
      expect(p.sections.length, 1);
      expect(p.sections.single.bpmStart, p.sections.single.bpmEnd);
      expect(p.sections.single.bpmStart, closeTo(140, 3));
    });

    test('a steady click track stays one section at its tempo', () {
      final t = beatsFrom((x) => 100.0, 100);
      final p = buildPlan(asAnalysis(t), options: const PlanOptions(steady: true));
      expect(p.sections.length, 1);
      expect(p.sections.single.bpmStart, closeTo(100, 0.1));
    });

    test('a ramp is flattened to its average, not followed', () {
      final t = beatsFrom((x) => 100 + 30 * math.min(1, x / 100), 120);
      final p = buildPlan(asAnalysis(t), options: const PlanOptions(steady: true));
      expect(p.sections.length, 1);
      expect(p.sections.single.bpmStart, p.sections.single.bpmEnd);
      expect(p.sections.single.bpmStart, inInclusiveRange(105, 130));
    });
  });

  group('audio file to plan through the real core', () {
    final lib = _libPath();
    final skip = lib == null ? 'core library not built (run core/build.sh)' : false;
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('shapes'));
    tearDown(() => dir.deleteSync(recursive: true));

    for (final name in ['fast ramp 80 to 160 in 20 s', 'oscillating 10% over 30 s', 'speed up then slow down']) {
      test(name, () async {
        final s = shapes[name]!;
        final truth = beatsFrom(s.bpm, s.total);
        const rate = 44100;
        final x = Float32List(((truth.last + 2) * rate).round());
        for (var k = 0; k < truth.length; k++) {
          final s0 = (truth[k] * rate).round();
          for (var i = 0; i < 260 && s0 + i < x.length; i++) {
            x[s0 + i] += (k % 4 == 0 ? 0.9 : 0.5) * math.sin(2 * pi * 1800 * i / rate) * math.exp(-i / 60);
          }
        }
        final path = '${dir.path}/c.wav';
        File(path).writeAsBytesSync(wav(x, rate));
        final a = await FfiAudioAnalyzer(libraryPath: lib).beats(path, AnalysisMode.click);
        final p = buildPlan(a);
        expect(playbackDrift(p, truth), lessThanOrEqualTo(s.driftMs + 2));
      }, skip: skip);
    }
  });
}
