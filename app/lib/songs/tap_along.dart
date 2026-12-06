/// Tap along: tap each section of a song as it starts, and get sections with bar counts.
library;

import '../engine/models.dart';
import 'song.dart';

/// Measures a tempo from taps on the beat.
class TapTempo {
  final List<Duration> _taps = [];

  /// A tap at [now]. Returns the tempo once there are enough taps (four), else null.
  /// A pause of more than two and a half seconds starts a new measurement.
  double? tap(Duration now) {
    if (_taps.isNotEmpty && (now - _taps.last).inMilliseconds > 2500)
      _taps.clear();
    _taps.add(now);
    if (_taps.length > 7) _taps.removeAt(0);
    if (_taps.length < 4) return null;
    final avg = (_taps.last - _taps.first).inMicroseconds / (_taps.length - 1);
    if (avg <= 0) return null;
    final bpm = 60e6 / avg;
    return (bpm.clamp(minSongBpm, maxSongBpm) * 10).round() / 10;
  }

  int get count => _taps.length;
  void reset() => _taps.clear();
}

/// A section type tapped at a moment in the song.
class TapMark {
  const TapMark(this.type, this.at);
  final CueWord type;

  /// When it started, counted from the first tap.
  final Duration at;
}

class TappedSection {
  const TappedSection({
    required this.type,
    required this.heard,
    required this.bars,
  });
  final CueWord type;

  /// How long it lasted, as tapped.
  final Duration heard;
  final int bars;
}

class TapAlongResult {
  const TapAlongResult({
    required this.sections,
    required this.bpm,
    required this.total,
  });
  final List<TappedSection> sections;

  /// The tempo the bars were worked out with: the one given, or the fitted one.
  final double bpm;
  final Duration total;

  int get totalBars => sections.fold(0, (a, s) => a + s.bars);
}

/// Works out the bars of each tapped section.
///
/// A section is as long as the time to the next tap (the last one lasts until [end]). Its bars
/// are that time divided by the length of a bar at [bpm] (one beat per beat of the meter,
/// [beatsPerBar] of them), to the nearest whole bar, and at least one.
///
/// With [fit], the tempo is nudged (within 6 %) to the one at which the sections come out as
/// whole bars most exactly: a tempo tapped by hand is rarely exact, and over a hundred bars a
/// small error adds up to a whole bar.
TapAlongResult tapAlongResult({
  required List<TapMark> marks,
  required Duration end,
  required double bpm,
  required int beatsPerBar,
  bool fit = false,
}) {
  if (marks.isEmpty)
    return TapAlongResult(sections: const [], bpm: bpm, total: Duration.zero);
  final durations = <Duration>[
    for (var i = 0; i < marks.length; i++)
      (i + 1 < marks.length
              ? marks[i + 1].at
              : (end > marks[i].at ? end : marks[i].at)) -
          marks[i].at,
  ];
  final total = durations.fold(Duration.zero, (a, d) => a + d);

  List<int> barsAt(double t) {
    final barSeconds = beatsPerBar * 60.0 / t;
    return [
      for (final d in durations)
        (d.inMicroseconds / 1e6 / barSeconds).round().clamp(1, maxBars),
    ];
  }

  var tempo = bpm;
  var bars = barsAt(tempo);
  if (fit && total > Duration.zero) {
    // Try tempos near the given one and keep the one at which every section lands closest to
    // a whole number of bars. Only the song's real tempo does that for all its sections at
    // once, so this also repairs a tempo that is off by more than half a bar in a long section
    // (where simply rounding would get the bar counts wrong).
    final lo = (bpm * 0.94).clamp(minSongBpm, maxSongBpm).toDouble();
    final hi = (bpm * 1.06).clamp(minSongBpm, maxSongBpm).toDouble();
    var best = bpm;
    var bestScore = double.infinity;
    for (var t = lo; t <= hi + 1e-9; t += 0.05) {
      final barSeconds = beatsPerBar * 60.0 / t;
      var score = 0.0;
      for (final d in durations) {
        final x = d.inMicroseconds / 1e6 / barSeconds;
        final whole = x.round() < 1 ? 1 : x.round();
        score += (x - whole).abs();
      }
      score +=
          (t - bpm).abs() *
          1e-4; // a tie goes to the tempo closest to the given one
      if (score < bestScore) {
        bestScore = score;
        best = t;
      }
    }
    tempo = (best * 10).round() / 10;
    bars = barsAt(tempo);
  }
  return TapAlongResult(
    sections: [
      for (var i = 0; i < marks.length; i++)
        TappedSection(type: marks[i].type, heard: durations[i], bars: bars[i]),
    ],
    bpm: tempo,
    total: total,
  );
}
