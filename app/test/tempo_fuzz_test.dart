// Random tempo shapes. For every shape the plan has to keep the one promise it makes: played
// back, the click stays within the drift it reports of the audio's own beats.
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/analysis/beat_analysis.dart';
import 'package:metronome_app/analysis/tempo_plan.dart';

/// A random tempo curve: a base tempo with a few random ramps, steps and wobbles.
double Function(double) randomShape(math.Random r, double total) {
  final base = 70 + r.nextDouble() * 110;
  final parts = <double Function(double)>[];
  final n = r.nextInt(4);
  for (var i = 0; i < n; i++) {
    final at = r.nextDouble() * total;
    switch (r.nextInt(3)) {
      case 0: // ramp over a stretch, then stays
        final len = 10 + r.nextDouble() * 60;
        final d = (r.nextDouble() - 0.4) * 40;
        parts.add((t) => d * ((t - at) / len).clamp(0.0, 1.0));
      case 1: // step
        final d = (r.nextDouble() - 0.5) * 30;
        parts.add((t) => t >= at ? d : 0.0);
      default: // wobble
        final amp = r.nextDouble() * 0.06 * base;
        final per = 3 + r.nextDouble() * 30;
        parts.add((t) => amp * math.sin(2 * math.pi * t / per));
    }
  }
  return (t) => (base + parts.fold(0.0, (a, f) => a + f(t))).clamp(45.0, 240.0);
}

List<double> beats(double Function(double) bpm, double total, math.Random r, double jitter) {
  final t = <double>[];
  var now = 1.0;
  while (now < total) {
    t.add(now + (jitter == 0 ? 0 : (r.nextDouble() - 0.5) * 2 * jitter));
    now += 60 / bpm(now - 1.0);
  }
  return t;
}

BeatAnalysis analysis(List<double> t, {bool accents = true}) => BeatAnalysis(
      duration: t.last + 1,
      times: t,
      strengths: [for (var i = 0; i < t.length; i++) accents && i % 4 == 0 ? 0.95 : 0.5],
      confidence: 1,
    );

/// Plays the plan, section by section, each starting on the audio's beat; returns the worst
/// distance to the audio's beats in ms.
double playback(TempoPlan p, List<double> t) {
  final per = p.beatsPerBar;
  final lead = p.leadInBeats;
  var worst = 0.0;
  var k = lead;
  for (final s in p.sections) {
    final n = s.bars * per;
    var now = t[math.min(k, t.length - 1)];
    for (var j = 0; j < n && k < t.length; j++) {
      worst = math.max(worst, (now - t[k]).abs());
      now += 60 / (s.bpmStart + (s.bpmEnd - s.bpmStart) * j / n);
      k++;
    }
  }
  return worst * 1000;
}

void main() {
  test('click mode: the reported drift is honest and small for 300 random shapes', () {
    final r = math.Random(2024);
    var worstOverall = 0.0;
    for (var i = 0; i < 300; i++) {
      final total = 40 + r.nextDouble() * 200;
      final t = beats(randomShape(r, total), total, r, 0);
      final p = buildPlan(analysis(t));
      if (p.sections.isEmpty) continue;
      final real = playback(p, t);
      worstOverall = math.max(worstOverall, real);
      expect(real, lessThanOrEqualTo(p.maxDriftMs + 1.5), reason: 'shape $i: played drift $real ms, plan says ${p.maxDriftMs}');
      expect(p.sections.every((s) => s.bars >= 1 && s.bpmStart > 20 && s.bpmEnd > 20 && s.bpmStart < 400 && s.bpmEnd < 400), isTrue, reason: 'shape $i');
      expect(p.sections.fold<int>(0, (a, s) => a + s.bars), p.bars, reason: 'shape $i: sections cover every bar');
    }
    print('worst click drift over 300 shapes: ${worstOverall.toStringAsFixed(1)} ms');
  });

  test('click mode: drift stays within the Exact tolerance except at a mid-bar jump', () {
    final r = math.Random(77);
    var over = 0;
    var n = 0;
    for (var i = 0; i < 200; i++) {
      final total = 60 + r.nextDouble() * 120;
      // no steps: smooth shapes only
      final base = 80 + r.nextDouble() * 80;
      final a = (r.nextDouble() - 0.4) * 50, per = 40 + r.nextDouble() * 60;
      final t = beats((x) => (base + a * math.sin(2 * math.pi * x / per)).clamp(50.0, 220.0), total, r, 0);
      final p = buildPlan(analysis(t));
      if (p.sections.isEmpty) continue;
      n++;
      final d = playback(p, t);
      if (d > 14) {
        over++;
        print('shape $i base ${base.toStringAsFixed(0)} amp ${a.toStringAsFixed(1)} per ${per.toStringAsFixed(0)} total ${total.toStringAsFixed(0)}: ${d.toStringAsFixed(1)} ms, reported ${p.maxDriftMs.toStringAsFixed(1)}, ${p.sections.length} sections, ${p.sections.map((s) => s.bars).join("/")} bars, ${p.sections.map((s) => s.driftMs.round()).join("/")} ms');
      }
    }
    expect(over, 0, reason: '$over of $n smooth shapes drifted more than 14 ms');
  });

  test('mix mode with timing jitter: never crashes, never claims less drift than it has', () {
    final r = math.Random(5);
    for (var i = 0; i < 150; i++) {
      final total = 40 + r.nextDouble() * 160;
      final t = beats(randomShape(r, total), total, r, 0.012)..sort();
      final p = buildPlan(analysis(t, accents: false), mode: AnalysisMode.mix);
      if (p.sections.isEmpty) continue;
      expect(playback(p, t), lessThanOrEqualTo(p.maxDriftMs + 1.5), reason: 'shape $i');
      expect(p.sections.length, lessThan(p.bars + 1), reason: 'shape $i');
    }
  });

  test('missing beats and doubled beats do not break the plan', () {
    final r = math.Random(9);
    for (var i = 0; i < 100; i++) {
      final total = 40 + r.nextDouble() * 100;
      var t = beats(randomShape(r, total), total, r, 0);
      // drop 3% of the beats and add a spurious one near 3%
      t = [for (final x in t) if (r.nextDouble() > 0.03) x];
      t = [for (final x in t) ...[x, if (r.nextDouble() < 0.03) x + 0.07]];
      t.sort();
      final p = buildPlan(analysis(t), mode: AnalysisMode.mix);
      for (final s in p.sections) {
        expect(s.bpmStart.isFinite && s.bpmEnd.isFinite, isTrue, reason: 'shape $i');
      }
    }
  });
}
