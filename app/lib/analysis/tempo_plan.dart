/// Turns beat times into a song: bars, a tempo for each bar, and sections that glide between
/// tempos where the song speeds up or slows down.
library;

import 'dart:math' as math;

import '../songs/song.dart';
import 'beat_analysis.dart';

class PlanOptions {
  const PlanOptions({
    this.beatsPerBar,
    this.ticksPerBeat = 1,
    this.tempoScale = 1,
    this.downbeatShift = 0,
    this.driftMs,
    this.minSectionBars = 1,
    this.steady = false,
  });

  /// Beats in a bar; null = work it out from the accents (falls back to 4).
  final int? beatsPerBar;

  /// Ticks that make up one beat (a click track that also ticks the eighths has 2).
  final int ticksPerBeat;

  /// 0.5 = the beats found are really half-beats (halve the tempo): every second one is used.
  /// 2 = double the tempo (a beat is added between each pair).
  final double tempoScale;

  /// Moves where the bar starts, in beats (when the first accent was guessed wrong).
  final int downbeatShift;

  /// How far the played click may stray from the beats in the audio inside a section, in
  /// milliseconds, before the section is split. Null = 12 for a click track, 120 for a full mix.
  final double? driftMs;

  /// The shortest section the tempo fit may make, in bars (sections found from the sound are at
  /// least four bars).
  final int minSectionBars;

  /// One fixed tempo for each section, however the beats wander (a live band at "about 140"):
  /// no glides and no splits for tempo drift. Sections found from the sound still split.
  final bool steady;

  PlanOptions copyWith({
    int? beatsPerBar,
    bool autoBeatsPerBar = false,
    int? ticksPerBeat,
    double? tempoScale,
    int? downbeatShift,
    double? driftMs,
    int? minSectionBars,
    bool? steady,
  }) =>
      PlanOptions(
        beatsPerBar: autoBeatsPerBar ? null : (beatsPerBar ?? this.beatsPerBar),
        ticksPerBeat: ticksPerBeat ?? this.ticksPerBeat,
        tempoScale: tempoScale ?? this.tempoScale,
        downbeatShift: downbeatShift ?? this.downbeatShift,
        driftMs: driftMs ?? this.driftMs,
        minSectionBars: minSectionBars ?? this.minSectionBars,
        steady: steady ?? this.steady,
      );
}

class PlanSection {
  const PlanSection({
    required this.name,
    required this.bars,
    required this.bpmStart,
    required this.bpmEnd,
    required this.firstBar,
    this.driftMs = 0,
  });
  final String name;

  /// The most the played click is off the beats of the audio inside this section, milliseconds.
  final double driftMs;
  final int bars;
  final double bpmStart;
  final double bpmEnd;

  /// Index of this section's first bar in [TempoPlan.barBpm].
  final int firstBar;

  bool get ramps => (bpmEnd - bpmStart).abs() >= 0.05;
}

class TempoPlan {
  const TempoPlan({
    required this.beatsPerBar,
    required this.accentsFound,
    required this.leadInBeats,
    required this.countInBars,
    required this.barBpm,
    required this.barStart,
    required this.sections,
    required this.confidence,
    required this.beatCount,
  });

  final int beatsPerBar;

  /// Whether the bar length and first bar came from louder ticks (else they are a guess).
  final bool accentsFound;
  final int leadInBeats;
  final int countInBars;

  /// Average tempo of each bar.
  final List<double> barBpm;

  /// Start of each bar in the audio, seconds.
  final List<double> barStart;
  final List<PlanSection> sections;
  final double confidence;
  final int beatCount;

  int get bars => barBpm.length;

  /// The most the played click is off the audio anywhere in the song, milliseconds.
  double get maxDriftMs => sections.isEmpty ? 0 : sections.map((s) => s.driftMs).reduce(math.max);
  double get minBpm => barBpm.isEmpty ? 0 : barBpm.reduce(math.min);
  double get maxBpm => barBpm.isEmpty ? 0 : barBpm.reduce(math.max);

  /// True when the tempo moves through the song (any section glides).
  bool get tempoChanges => sections.any((s) => s.ramps) || (sections.map((s) => s.bpmStart.round()).toSet().length > 1);

  Song toSong(String id, String name) => Song(
        id: id,
        name: name,
        sections: [
          for (var i = 0; i < sections.length; i++)
            SongSection(
              name: sections[i].name,
              bars: sections[i].bars,
              bpmStart: sections[i].bpmStart,
              bpmEnd: sections[i].bpmEnd,
              num: beatsPerBar,
              den: 4,
              countInBars: i == 0 ? countInBars : 0,
            ),
        ],
      );
}

// ------------------------------------------------------------------------------------------

/// Picks the beats to count: every [k]th tick, starting at the tick whose strengths are highest.
({List<double> times, List<double> strengths}) thinTicks(List<double> t, List<double> s, int k) {
  if (k <= 1) return (times: t, strengths: s);
  var bestPhase = 0;
  var best = -1.0;
  for (var p = 0; p < k; p++) {
    var sum = 0.0, n = 0;
    for (var i = p; i < s.length; i += k) {
      sum += s[i];
      n++;
    }
    if (n > 0 && sum / n > best) {
      best = sum / n;
      bestPhase = p;
    }
  }
  return (
    times: [for (var i = bestPhase; i < t.length; i += k) t[i]],
    strengths: [for (var i = bestPhase; i < s.length; i += k) s[i]],
  );
}

/// Halves (every second beat) or doubles (a beat between each pair) the beat list.
({List<double> times, List<double> strengths}) scaleBeats(List<double> t, List<double> s, double scale) {
  if (scale == 0.5) {
    return (
      times: [for (var i = 0; i < t.length; i += 2) t[i]],
      strengths: [for (var i = 0; i < s.length; i += 2) s[i]],
    );
  }
  if (scale == 2) {
    final nt = <double>[], ns = <double>[];
    for (var i = 0; i < t.length; i++) {
      nt.add(t[i]);
      ns.add(s[i]);
      if (i + 1 < t.length) {
        nt.add((t[i] + t[i + 1]) / 2);
        ns.add(0);
      }
    }
    return (times: nt, strengths: ns);
  }
  return (times: t, strengths: s);
}

/// Looks for a repeating louder tick: how many beats in a bar, and which beat starts one.
/// Returns null when the ticks are all alike.
({int beats, int phase})? detectBar(List<double> strengths) {
  if (strengths.length < 16) return null;
  final results = <int, ({double contrast, int phase})>{};
  for (var p = 2; p <= 12; p++) {
    // a bar length only counts if it repeats: with a few ticks, any long "bar" can pick out
    // its two loudest ticks (a count-in, say) and look strongly accented
    if (strengths.length ~/ p < 4) continue;
    var bestC = -1.0;
    var bestPhase = 0;
    for (var ph = 0; ph < p; ph++) {
      var a = 0.0, an = 0, b = 0.0, bn = 0;
      for (var i = 0; i < strengths.length; i++) {
        if (i % p == ph) {
          a += strengths[i];
          an++;
        } else {
          b += strengths[i];
          bn++;
        }
      }
      if (an == 0 || bn == 0) continue;
      final c = a / an - b / bn;
      if (c > bestC) {
        bestC = c;
        bestPhase = ph;
      }
    }
    results[p] = (contrast: bestC, phase: bestPhase);
  }
  if (results.isEmpty) return null;
  final best = results.values.map((r) => r.contrast).reduce(math.max);
  if (best < 0.15) return null;
  // the shortest bar that explains the accents (an 8-beat pattern also "explains" a 4-beat one)
  for (var p = 2; p <= 12; p++) {
    final r = results[p];
    if (r != null && r.contrast >= 0.85 * best) return (beats: p, phase: r.phase);
  }
  return null;
}

double _mean(List<double> v, int a, int b) {
  var s = 0.0;
  for (var i = a; i < b; i++) {
    s += v[i];
  }
  return s / math.max(1, b - a);
}

// ---- fitting sections to the real beat times
//
// A section plays its beats at a tempo that moves in a straight line from [start] to [end]
// (the engine steps the tempo once per beat). Starting and ending a section on the audio's own
// beat times keeps the error from adding up from one section to the next.

class _Fit {
  _Fit(this.start, this.end, this.drift);
  final double start, end;

  /// Largest distance between a played beat and the audio's beat, seconds.
  final double drift;
}

/// Beat times with quick wobble removed: each time becomes the average of the beats around it
/// ([half] either side; fewer near the ends). A steady or smoothly changing tempo is unchanged.
List<double> _smoothBeats(List<double> t, int half) {
  final n = t.length;
  return [
    for (var i = 0; i < n; i++)
      () {
        final h = math.min(half, math.min(i, n - 1 - i));
        var sum = 0.0;
        for (var j = i - h; j <= i + h; j++) {
          sum += t[j];
        }
        return sum / (2 * h + 1);
      }()
  ];
}

class _Beats {
  _Beats(this.t);
  final List<double> t;

  /// Beat time by index, carried on past the last beat at the last interval.
  double at(int i) {
    if (i < t.length) return t[i];
    final last = t.length - 1;
    return t[last] + (i - last) * (t[last] - t[last - 1]);
  }
}

/// The start tempo that makes [n] beats last [target] seconds when the tempo changes by [r].
double? _solveStart(double r, int n, double target) {
  var s = 60.0 * n / target - r / 2;
  for (var it = 0; it < 8; it++) {
    if (s < 20 || s + r < 20) return null;
    var d = 0.0, dd = 0.0;
    for (var j = 0; j < n; j++) {
      final b = s + r * j / n;
      d += 60.0 / b;
      dd -= 60.0 / (b * b);
    }
    final step = (d - target) / dd;
    s -= step;
    if (step.abs() < 1e-7) break;
  }
  return s < 20 || s + r < 20 || s > 400 || s + r > 400 ? null : s;
}

({double rms, double max}) _deviation(_Beats b, int i0, int n, double s, double r) {
  var now = b.at(i0);
  final t0 = now;
  var sq = 0.0, mx = 0.0;
  for (var j = 0; j < n; j++) {
    final d = now - b.at(i0 + j);
    sq += d * d;
    mx = math.max(mx, d.abs());
    now += 60.0 / (s + r * j / n);
  }
  if (t0 < 0) return (rms: 0, max: 0);
  return (rms: math.sqrt(sq / n), max: mx);
}

/// The best straight-line tempo for the [n] beats from beat [i0]: it ends on the audio's own beat.
_Fit _fitSection(_Beats b, int i0, int n, {bool flat = false}) {
  final target = b.at(i0 + n) - b.at(i0);
  if (flat && n >= 1 && target > 0) {
    final f = _solveStart(0, n, target);
    if (f != null) return _Fit(f, f, _deviation(b, i0, n, f, 0).max);
  }
  if (n < 2 || target <= 0) return _Fit(60.0 * n / math.max(target, 1e-3), 60.0 * n / math.max(target, 1e-3), 0);
  final h = n ~/ 2;
  final bpmA = 60.0 * h / (b.at(i0 + h) - b.at(i0));
  final bpmB = 60.0 * (n - h) / (b.at(i0 + n) - b.at(i0 + h));
  final r0 = 2 * (bpmB - bpmA);
  double? bestR;
  var bestS = 0.0, bestRms = double.infinity;
  void tryR(double r) {
    final s = _solveStart(r, n, target);
    if (s == null) return;
    final d = _deviation(b, i0, n, s, r);
    if (d.rms < bestRms) {
      bestRms = d.rms;
      bestR = r;
      bestS = s;
    }
  }

  tryR(0);
  final w = math.max(8.0, r0.abs() * 0.7 + 4);
  const steps = 24;
  for (var k = 0; k <= steps; k++) {
    tryR(r0 - w + 2 * w * k / steps);
  }
  // refine around the best
  var step = 2 * w / steps;
  for (var it = 0; it < 14; it++) {
    final c = bestR ?? r0;
    tryR(c - step / 2);
    tryR(c + step / 2);
    step /= 2;
  }
  final r = bestR ?? 0.0;
  var s = bestS;
  if (bestR == null) {
    s = 60.0 * n / target;
  }
  // a straight-through tempo when a glide would not be any better
  final straight = _solveStart(0, n, target);
  if (straight != null) {
    final df = _deviation(b, i0, n, straight, 0);
    final dg = _deviation(b, i0, n, s, r);
    if (df.max <= dg.max + 0.002 || r.abs() < 0.15) return _Fit(straight, straight, df.max);
  }
  return _Fit(s, s + r, _deviation(b, i0, n, s, r).max);
}

/// Cuts the bars into the fewest sections whose beats stay within [tol] seconds of the audio.
/// [forced] are cuts that must stay (where the sound changes).
List<int> _segment(_Beats b, int lead, int per, int bars, List<int> forced, double tol, int minBars, {bool flat = false}) {
  _Fit fit(int a, int z) => _fitSection(b, lead + a * per, (z - a) * per, flat: flat);
  final edges = [0, ...forced, bars];
  final cuts = <int>[];
  for (var e = 0; e + 1 < edges.length; e++) {
    final span0 = edges[e], span1 = edges[e + 1];
    var a = span0;
    while (a < span1) {
      // the longest stretch from [a] that stays within tolerance (grow, then bisect)
      var lo = math.min(span1, a + 1), hi = lo;
      var step = 2;
      while (hi < span1 && fit(a, math.min(span1, a + step)).drift <= tol) {
        lo = math.min(span1, a + step);
        hi = lo;
        if (lo >= span1) break;
        step *= 2;
      }
      if (lo < span1) {
        var good = lo, bad = math.min(span1, a + step);
        if (bad <= good) bad = math.min(span1, good + 1);
        while (bad - good > 1) {
          final mid = (good + bad) ~/ 2;
          if (fit(a, mid).drift <= tol) {
            good = mid;
          } else {
            bad = mid;
          }
        }
        lo = good;
      }
      final end = math.max(lo, math.min(span1, a + minBars));
      a = end;
      if (a < span1) cuts.add(a);
    }
    if (e + 1 < edges.length - 1) cuts.add(span1);
  }
  final all = ({...cuts}.toList()..sort());
  // a last stretch shorter than the minimum belongs to the section before it
  while (all.isNotEmpty && bars - all.last < minBars && !forced.contains(all.last)) {
    all.removeLast();
  }
  // move each cut to where the two sides fit best (a kink in the tempo sits on a cut)
  for (var i = 0; i < all.length; i++) {
    if (forced.contains(all[i])) continue;
    final a = i == 0 ? 0 : all[i - 1], z = i + 1 < all.length ? all[i + 1] : bars;
    var bestC = all[i];
    var bestD = math.max(fit(a, all[i]).drift, fit(all[i], z).drift);
    for (var c = math.max(a + minBars, all[i] - 4); c <= math.min(z - minBars, all[i] + 4); c++) {
      final d = math.max(fit(a, c).drift, fit(c, z).drift);
      if (d < bestD - 1e-6) {
        bestD = d;
        bestC = c;
      }
    }
    all[i] = bestC;
  }
  return all;
}

/// Bars where the sound changes character (louder, brighter, quieter), from the per-beat features.
List<int> audioBoundaries(AudioFeatures f, int firstBeat, int beatsPerBar, int bars, {required int minBars}) {
  if (bars < 2 * minBars) return const [];
  final loud = <double>[], bright = <double>[];
  for (var b = 0; b < bars; b++) {
    final a = firstBeat + b * beatsPerBar, z = math.min(f.loud.length, a + beatsPerBar);
    if (a >= z) break;
    loud.add(math.log(_mean(f.loud, a, z) + 1e-4));
    bright.add(_mean(f.bright, a, z));
  }
  final n = loud.length;
  if (n < 2 * minBars) return const [];
  List<double> norm(List<double> v) {
    final m = _mean(v, 0, v.length);
    var s = 0.0;
    for (final x in v) {
      s += (x - m) * (x - m);
    }
    final sd = math.sqrt(s / v.length);
    return [for (final x in v) sd < 1e-9 ? 0.0 : (x - m) / sd];
  }

  final l = norm(loud), br = norm(bright);
  final w = math.min(4, minBars);
  final novelty = List<double>.filled(n, 0);
  for (var i = w; i <= n - w; i++) {
    final dl = _mean(l, i, i + w) - _mean(l, i - w, i);
    final db = _mean(br, i, i + w) - _mean(br, i - w, i);
    novelty[i] = math.sqrt(dl * dl + 0.6 * db * db);
  }
  final mean = _mean(novelty, 0, n);
  var sq = 0.0;
  for (final v in novelty) {
    sq += (v - mean) * (v - mean);
  }
  final thr = mean + 1.0 * math.sqrt(sq / n);
  final peaks = <int>[];
  for (var i = w; i <= n - w; i++) {
    if (novelty[i] < thr) continue;
    var isPeak = true;
    for (var j = math.max(0, i - minBars + 1); j < math.min(n, i + minBars); j++) {
      if (novelty[j] > novelty[i] || (novelty[j] == novelty[i] && j < i)) isPeak = false;
    }
    if (isPeak) peaks.add(i);
  }
  // sections are usually a multiple of four bars: snap a boundary that is one bar off
  return [
    for (final p in peaks)
      if (p % 4 == 1) p - 1 else if (p % 4 == 3 && p + 1 < n) p + 1 else p
  ];
}

TempoPlan buildPlan(
  BeatAnalysis a, {
  AudioFeatures? features,
  PlanOptions options = const PlanOptions(),
  AnalysisMode mode = AnalysisMode.click,
}) {
  var beats = thinTicks(a.times, a.strengths, options.ticksPerBeat);
  beats = scaleBeats(beats.times, beats.strengths, options.tempoScale);
  final t = beats.times;
  final s = beats.strengths;
  final bar = detectBar(s);
  final accents = bar != null && mode == AnalysisMode.click;
  final per = options.beatsPerBar ?? (accents ? bar.beats : 4);
  var phase = options.beatsPerBar == null && accents ? bar.phase : 0;
  if (options.beatsPerBar != null && accents) {
    // the user gave the bar length: find where its louder tick falls
    var bestPh = 0;
    var best = -double.infinity;
    for (var ph = 0; ph < per; ph++) {
      var x = 0.0, n = 0;
      for (var i = ph; i < s.length; i += per) {
        x += s[i];
        n++;
      }
      if (n > 0 && x / n > best) {
        best = x / n;
        bestPh = ph;
      }
    }
    phase = bestPh;
  }
  phase = ((phase + options.downbeatShift) % per + per) % per;
  final lead = phase;
  final bars = (t.length - lead) ~/ per;
  if (bars < 2) {
    return TempoPlan(
      beatsPerBar: per, accentsFound: accents, leadInBeats: lead, countInBars: 0, barBpm: const [],
      barStart: const [], sections: const [], confidence: a.confidence, beatCount: t.length);
  }
  final barStart = <double>[], barBpm = <double>[];
  for (var i = 0; i < bars; i++) {
    final i0 = lead + i * per;
    barStart.add(t[i0]);
    final dur = i0 + per < t.length ? t[i0 + per] - t[i0] : (t[i0 + per - 1] - t[i0]) * per / math.max(1, per - 1);
    barBpm.add(60.0 * per / dur);
  }
  var shown = barBpm;
  if (mode == AnalysisMode.mix && shown.length >= 3) {
    shown = [
      for (var i = 0; i < shown.length; i++)
        if (i == 0 || i == shown.length - 1) shown[i] else ([shown[i - 1], shown[i], shown[i + 1]]..sort())[1]
    ];
  }
  final tol = (options.driftMs ?? (mode == AnalysisMode.click ? 12.0 : 120.0)) / 1000.0;
  final minBars = options.minSectionBars;
  // A band's timing wobbles from bar to bar; a click cannot follow that and it is not a tempo
  // change. In a full mix the sections are fitted to the beat times with the quick wobble
  // smoothed out (a few bars wide), and the drift reported is still against the real beats.
  final rawBeats = _Beats(t);
  final beatsList = mode == AnalysisMode.mix ? _Beats(_smoothBeats(t, 12)) : rawBeats;
  // where the sound changes character (only these are forced cuts; tempo cuts come from the fit)
  final forced = <int>[];
  if (features != null) {
    var last = 0;
    const audioMin = 4;
    for (final c in (audioBoundaries(features, lead, per, bars, minBars: audioMin)..sort())) {
      if (c - last >= audioMin && bars - c >= audioMin) {
        forced.add(c);
        last = c;
      }
    }
  }
  final cutList = _segment(beatsList, lead, per, bars, forced, options.steady ? 1e6 : tol, minBars, flat: options.steady);
  final edges = [0, ...cutList, bars];
  final sections = <PlanSection>[];
  // stored to 3 decimals: rounding must not add error that the drift figure leaves out
  double r2(double v) => (v * 1000).round() / 1000;
  for (var i = 0; i + 1 < edges.length; i++) {
    final a0 = edges[i], b0 = edges[i + 1];
    final f0 = _fitSection(beatsList, lead + a0 * per, (b0 - a0) * per, flat: options.steady);
    final start = r2(f0.start), end = r2(f0.end);
    final real = _deviation(rawBeats, lead + a0 * per, (b0 - a0) * per, start, end - start).max;
    sections.add(PlanSection(
      name: 'Section ${i + 1}',
      bars: b0 - a0,
      bpmStart: start,
      bpmEnd: end,
      firstBar: a0,
      driftMs: real * 1000,
    ));
  }
  for (var i = 0; i < barBpm.length; i++) {
    barBpm[i] = shown[i];
  }
  return TempoPlan(
    beatsPerBar: per,
    accentsFound: accents,
    leadInBeats: lead,
    countInBars: math.min(4, lead ~/ per),
    barBpm: barBpm,
    barStart: barStart,
    sections: sections,
    confidence: a.confidence,
    beatCount: t.length,
  );
}
