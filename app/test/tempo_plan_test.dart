import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/analysis/beat_analysis.dart';
import 'package:metronome_app/analysis/tempo_plan.dart';

/// Beat times for tempo segments: each is (bars, bpmStart, bpmEnd), tempo linear per beat.
List<double> beatsFor(List<(int, double, double)> segs, {int per = 4, double first = 1.0, int leadIn = 0}) {
  final t = <double>[];
  var now = first;
  for (var i = 0; i < leadIn; i++) {
    t.add(now);
    now += 60 / segs.first.$2;
  }
  for (final (bars, b0, b1) in segs) {
    final total = bars * per;
    for (var k = 0; k < total; k++) {
      t.add(now);
      final bpm = b0 + (b1 - b0) * k / total;
      now += 60 / bpm;
    }
  }
  t.add(now);
  return t;
}

BeatAnalysis analysis(List<double> t, {int per = 4, int lead = 0, bool accents = true}) => BeatAnalysis(
      duration: t.last + 1,
      times: t,
      strengths: [for (var i = 0; i < t.length; i++) accents && (i - lead) % per == 0 ? 0.95 : 0.55],
      confidence: 0.9,
    );

void main() {
  group('click track to plan', () {
    test('a steady click becomes one section', () {
      final p = buildPlan(analysis(beatsFor([(32, 120, 120)])));
      expect(p.beatsPerBar, 4);
      expect(p.accentsFound, isTrue);
      expect(p.sections, hasLength(1));
      expect(p.sections.single.bars, 32);
      expect(p.sections.single.bpmStart, closeTo(120, 0.15));
      expect(p.sections.single.ramps, isFalse);
    });

    test('a steady ramp becomes one gliding section with the right ends', () {
      final p = buildPlan(analysis(beatsFor([(64, 118, 142)])));
      expect(p.sections, hasLength(1));
      expect(p.sections.single.bars, 64);
      expect(p.sections.single.bpmStart, closeTo(118, 0.5));
      expect(p.sections.single.bpmEnd, closeTo(142, 0.7));
      expect(p.tempoChanges, isTrue);
    });

    test('steady, then a ramp, then steady: three sections at the right bars', () {
      final p = buildPlan(analysis(beatsFor([(16, 110, 110), (24, 110, 140), (16, 140, 140)])));
      expect(p.sections.map((s) => s.bars).toList(), [16, 24, 16]);
      expect(p.sections[0].bpmStart, closeTo(110, 0.3));
      expect(p.sections[0].ramps, isFalse);
      expect(p.sections[1].bpmStart, closeTo(110, 1.0));
      expect(p.sections[1].bpmEnd, closeTo(140, 1.0));
      expect(p.sections[2].bpmStart, closeTo(140, 0.3));
    });

    test('a tempo jump (not a glide) splits where it happens', () {
      final p = buildPlan(analysis(beatsFor([(12, 100, 100), (12, 130, 130)])));
      expect(p.sections.map((s) => s.bars).toList(), [12, 12]);
      expect(p.sections[1].bpmStart, closeTo(130, 0.3));
    });

    test('the plan plays the same beat times back (drift under a few ms over a long ramp)', () {
      final truth = beatsFor([(40, 118, 142)]);
      final p = buildPlan(analysis(truth));
      final s = p.sections.single;
      var now = p.barStart.first;
      var worst = 0.0;
      final total = s.bars * 4;
      for (var k = 0; k < total; k++) {
        worst = math.max(worst, (now - truth[k]).abs());
        now += 60 / (s.bpmStart + (s.bpmEnd - s.bpmStart) * k / total);
      }
      expect(worst * 1000, lessThan(60), reason: 'worst drift ${worst * 1000} ms');
    });

    test('accents give the bar length: 3, 5, 7', () {
      for (final per in [3, 5, 7]) {
        final p = buildPlan(analysis(beatsFor([(16, 120, 120)], per: per), per: per));
        expect(p.beatsPerBar, per, reason: '$per');
        expect(p.sections.single.bars, 16, reason: '$per');
      }
    });

    test('ticks before the first accent are a lead-in, not part of the first bar', () {
      // two quiet ticks, then accents on every fourth tick
      final t = beatsFor([(16, 120, 120)], leadIn: 2);
      final p = buildPlan(analysis(t, lead: 2));
      expect(p.leadInBeats, 2);
      expect(p.sections.single.bars, 16);
      expect(p.barStart.first, closeTo(t[2], 1e-9));
    });

    test('a whole bar of lead-in becomes a count-in bar', () {
      final t = beatsFor([(16, 120, 120)], leadIn: 4);
      final strengths = [for (var i = 0; i < t.length; i++) i < 4 ? 0.5 : ((i - 4) % 4 == 0 ? 0.95 : 0.55)];
      final p = buildPlan(BeatAnalysis(duration: 40, times: t, strengths: strengths, confidence: 1));
      expect(p.leadInBeats % 4, 0);
    });

    test('without accents the bar is a guess of four and says so', () {
      final p = buildPlan(analysis(beatsFor([(16, 120, 120)]), accents: false));
      expect(p.accentsFound, isFalse);
      expect(p.beatsPerBar, 4);
    });

    test('the bar length can be set by hand, and the first beat shifted', () {
      final p = buildPlan(analysis(beatsFor([(16, 120, 120)]), accents: false), options: const PlanOptions(beatsPerBar: 3, downbeatShift: 1));
      expect(p.beatsPerBar, 3);
      expect(p.leadInBeats, 1);
    });

    test('a click that also ticks the eighths: two ticks per beat', () {
      final base = beatsFor([(16, 90, 90)]);
      final ticks = <double>[], str = <double>[];
      for (var i = 0; i < base.length - 1; i++) {
        ticks.add(base[i]);
        str.add(i % 4 == 0 ? 0.95 : 0.6);
        ticks.add((base[i] + base[i + 1]) / 2);
        str.add(0.3);
      }
      final a = BeatAnalysis(duration: 40, times: ticks, strengths: str, confidence: 1);
      final p = buildPlan(a, options: const PlanOptions(ticksPerBeat: 2));
      expect(p.beatsPerBar, 4);
      expect(p.sections.single.bpmStart, closeTo(90, 0.3));
    });

    test('halve and double: a detector that found half-beats or double-beats', () {
      final fast = beatsFor([(16, 240, 240)]);
      final halved = buildPlan(analysis(fast, accents: false), options: const PlanOptions(tempoScale: 0.5));
      expect(halved.sections.single.bpmStart, closeTo(120, 0.5));
      final slow = beatsFor([(16, 60, 60)]);
      final doubled = buildPlan(analysis(slow, accents: false), options: const PlanOptions(tempoScale: 2));
      expect(doubled.sections.single.bpmStart, closeTo(120, 0.5));
    });

    test('too few beats make no plan', () {
      final p = buildPlan(analysis([1, 1.5, 2, 2.5, 3]));
      expect(p.sections, isEmpty);
    });

    test('toSong builds an editable song with the ramps, meter and count-in', () {
      final p = buildPlan(analysis(beatsFor([(8, 100, 100), (16, 100, 130)])));
      final song = p.toSong('x', 'My ramp');
      expect(song.name, 'My ramp');
      expect(song.sections.length, p.sections.length);
      expect(song.sections.last.bpmEnd, closeTo(130, 1.0));
      expect(song.sections.first.num, 4);
      expect(song.sections.first.den, 4);
    });
  });

  group('full mix to plan', () {
    test('ordinary jitter in the beats does not make false sections', () {
      final rnd = math.Random(3);
      final t = beatsFor([(48, 124, 124)]).map((v) => v + (rnd.nextDouble() - 0.5) * 0.016).toList();
      final p = buildPlan(analysis(t, accents: false), mode: AnalysisMode.mix);
      expect(p.sections, hasLength(1));
      expect(p.sections.single.bpmStart, closeTo(124, 0.7));
    });

    test('a smooth ramp with jitter stays one gliding section', () {
      final rnd = math.Random(5);
      final t = beatsFor([(64, 108, 138)]).map((v) => v + (rnd.nextDouble() - 0.5) * 0.02).toList();
      final p = buildPlan(analysis(t, accents: false), mode: AnalysisMode.mix);
      expect(p.sections, hasLength(1));
      expect(p.sections.single.bpmStart, closeTo(108, 1.5));
      expect(p.sections.single.bpmEnd, closeTo(138, 2.0));
    });
  });

  group('sections from the sound', () {
    AudioFeatures twoStep(int beats, List<int> changeBars) {
      final loud = <double>[], bright = <double>[];
      for (var i = 0; i < beats; i++) {
        final bar = i ~/ 4;
        final level = changeBars.where((c) => bar >= c).length;
        loud.add(level.isEven ? 0.05 : 0.25);
        bright.add(level.isEven ? 0.15 : 0.3);
      }
      return AudioFeatures(loud, bright);
    }

    test('loud and quiet stretches become sections at the right bars', () {
      final t = beatsFor([(48, 120, 120)]);
      final p = buildPlan(analysis(t), features: twoStep(t.length, [8, 24, 32]));
      expect(p.sections.map((s) => s.bars).toList(), [8, 16, 8, 16]);
    });

    test('a boundary one bar off the usual four-bar grid is snapped', () {
      final t = beatsFor([(48, 120, 120)]);
      final p = buildPlan(analysis(t), features: twoStep(t.length, [9, 25]));
      expect(p.sections.first.bars % 4, 0);
    });

    test('no change in the sound adds no boundaries', () {
      final t = beatsFor([(48, 120, 120)]);
      final p = buildPlan(analysis(t), features: AudioFeatures(List.filled(t.length, 0.1), List.filled(t.length, 0.2)));
      expect(p.sections, hasLength(1));
    });

    test('tempo boundaries and sound boundaries combine', () {
      final t = beatsFor([(16, 120, 120), (16, 120, 140), (16, 140, 140)]);
      final p = buildPlan(analysis(t), features: twoStep(t.length, [32]));
      expect(p.sections.length, greaterThanOrEqualTo(3));
      expect(p.sections.fold<int>(0, (n, s) => n + s.bars), 48);
    });
  });

  group('bar length on short data', () {
    test('a count-in that sounds different does not make a long bar', () {
      // 5 bars of 4: the first bar (a count-in) is louder on every beat
      final s = <double>[for (var i = 0; i < 20; i++) i < 4 ? 1.0 : (i % 4 == 0 ? 0.9 : 0.55)];
      expect(detectBar(s)?.beats ?? 4, 4);
    });
    test('too few ticks to know the bar returns nothing rather than a guess', () {
      expect(detectBar([for (var i = 0; i < 15; i++) 0.5]), isNull);
    });
  });
}
