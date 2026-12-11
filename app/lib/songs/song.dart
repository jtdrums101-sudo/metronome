/// Songs: an ordered list of sections, each with its own tempo, meter,
/// number of bars and (optional) count-in.
library;

import '../engine/models.dart';
import '../state/meter.dart';

const minSongBpm = 20.0;
const maxSongBpm = 300.0;
const maxBars = 999;

// Top-level so `num` still means the number type (SongSection has a field called num).
double? _asDouble(Object? v) => v is num ? v.toDouble() : null;
int? _asInt(Object? v) => v is num ? v.toInt() : null;

class SongSection {
  const SongSection({
    this.name = '',
    this.bars = 8,
    this.bpmStart = 120,
    double? bpmEnd,
    this.num = 4,
    this.den = 4,
    this.subdiv = 1,
    this.countInBars = 0,
    this.groups = const [],
    this.cue,
    this.groove,
    this.fill,
  }) : bpmEnd = bpmEnd ?? bpmStart;

  /// The drum groove this section plays (a groove id; null = no drums here) and the fill that
  /// replaces it on the section's last bar (null = none).
  final String? groove;
  final String? fill;

  /// Spoken before this section starts (when voice cues are on).
  final CueWord? cue;

  final String name;
  final int bars;
  final double bpmStart;

  /// Equal to [bpmStart] for a steady tempo; otherwise the tempo glides there.
  final double bpmEnd;
  final int num;
  final int den;
  final int subdiv;
  final int countInBars;
  final List<int> groups;

  bool get isRamp => bpmEnd != bpmStart;

  SongSection copyWith({
    String? name,
    int? bars,
    double? bpmStart,
    double? bpmEnd,
    int? num,
    int? den,
    int? subdiv,
    int? countInBars,
    List<int>? groups,
    CueWord? cue,
    bool clearCue = false,
    String? groove,
    bool clearGroove = false,
    String? fill,
    bool clearFill = false,
  }) =>
      SongSection(
        name: name ?? this.name,
        bars: bars ?? this.bars,
        bpmStart: bpmStart ?? this.bpmStart,
        bpmEnd: bpmEnd ?? this.bpmEnd,
        num: num ?? this.num,
        den: den ?? this.den,
        subdiv: subdiv ?? this.subdiv,
        countInBars: countInBars ?? this.countInBars,
        groups: groups ?? this.groups,
        cue: clearCue ? null : (cue ?? this.cue),
        groove: clearGroove ? null : (groove ?? this.groove),
        fill: clearFill ? null : (fill ?? this.fill),
      ).sanitized();

  /// New time signature, played straight (only the first beat accented). Accent
  /// grouping such as 2+2+3 is something the user chooses afterwards.
  SongSection withMeter(int num, int den) {
    final n = num.clamp(1, 16);
    final d = allowedDenominators.contains(den) ? den : 4;
    return copyWith(num: n, den: d, groups: const <int>[]);
  }

  /// Clamps everything into the ranges the engine accepts.
  SongSection sanitized() {
    final n = num.clamp(1, 16);
    final d = allowedDenominators.contains(den) ? den : 4;
    final g = groups.fold<int>(0, (a, b) => a + b) == n && groups.length <= 8 && groups.length >= 2
        ? groups
        : const <int>[];
    return SongSection(
      name: name,
      bars: bars.clamp(1, maxBars),
      bpmStart: bpmStart.clamp(minSongBpm, maxSongBpm).toDouble(),
      bpmEnd: bpmEnd.clamp(minSongBpm, maxSongBpm).toDouble(),
      num: n,
      den: d,
      subdiv: subdiv.clamp(1, 8),
      countInBars: countInBars.clamp(0, 8),
      groups: g,
      cue: cue,
      groove: groove,
      fill: fill,
    );
  }

  Section toEngine() => Section(
        bars: bars,
        bpmStart: bpmStart,
        bpmEnd: bpmEnd,
        num: num,
        den: den,
        subdiv: subdiv,
        countInBars: countInBars,
        groups: groups,
        cue: cue,
      );

  Map<String, dynamic> toJson() => {
        'name': name,
        'bars': bars,
        'bpmStart': bpmStart,
        'bpmEnd': bpmEnd,
        'num': num,
        'den': den,
        'subdiv': subdiv,
        'countInBars': countInBars,
        'groups': groups,
        if (cue != null) 'cue': cue!.key,
        if (groove != null) 'groove': groove,
        if (fill != null) 'fill': fill,
      };

  factory SongSection.fromJson(Map<String, dynamic> j) {
    double d(String k, double fallback) => _asDouble(j[k]) ?? fallback;
    int i(String k, int fallback) => _asInt(j[k]) ?? fallback;
    final start = d('bpmStart', 120);
    return SongSection(
      name: (j['name'] as String?) ?? '',
      bars: i('bars', 8),
      bpmStart: start,
      bpmEnd: d('bpmEnd', start),
      num: i('num', 4),
      den: i('den', 4),
      subdiv: i('subdiv', 1),
      countInBars: i('countInBars', 0),
      groups: [for (final g in (j['groups'] as List? ?? const [])) _asInt(g) ?? 1],
      cue: CueWord.fromKey(j['cue'] as String?),
      groove: j['groove'] as String?,
      fill: j['fill'] as String?,
    ).sanitized();
  }

  /// Seconds this section lasts, matching how the engine steps through beats.
  double seconds() {
    double beatSec(double bpm) => 60.0 / bpm;
    var total = countInBars * num * beatSec(bpmStart);
    final beats = bars * num;
    for (var j = 0; j < beats; j++) {
      final bpm = isRamp ? bpmStart + (bpmEnd - bpmStart) * (j / beats) : bpmStart;
      total += beatSec(bpm);
    }
    return total;
  }
}

class Song {
  const Song({
    required this.id,
    this.name = 'New song',
    this.sections = const [],
    this.loop = false,
    this.drums = true,
    this.click = true,
  });

  final String id;
  final String name;
  final List<SongSection> sections;

  /// Repeat from the top when the last section ends (the count-in is skipped on repeats).
  final bool loop;

  /// Play the sections' drum grooves, and play the click. Either can be turned off to practise
  /// with just the other (drums need grooves on the sections to make any sound).
  final bool drums;
  final bool click;

  /// True when at least one section has a groove.
  bool get hasDrums => sections.any((s) => s.groove != null);

  Song copyWith({String? name, List<SongSection>? sections, bool? loop, bool? drums, bool? click}) => Song(
        id: id,
        name: name ?? this.name,
        sections: sections ?? this.sections,
        loop: loop ?? this.loop,
        drums: drums ?? this.drums,
        click: click ?? this.click,
      );

  int get totalBars => sections.fold(0, (a, s) => a + s.bars);

  Duration get duration =>
      Duration(milliseconds: (sections.fold<double>(0, (a, s) => a + s.seconds()) * 1000).round());

  List<Section> toEngineSections() => [for (final s in sections) s.toEngine()];

  /// "3 sections · 24 bars · 90–140 BPM"
  String get summary {
    if (sections.isEmpty) return 'No sections yet';
    var lo = double.infinity, hi = 0.0;
    for (final s in sections) {
      lo = [lo, s.bpmStart, s.bpmEnd].reduce((a, b) => a < b ? a : b);
      hi = [hi, s.bpmStart, s.bpmEnd].reduce((a, b) => a > b ? a : b);
    }
    final tempo = lo.round() == hi.round() ? '${lo.round()} BPM' : '${lo.round()}–${hi.round()} BPM';
    final n = sections.length;
    return '$n section${n == 1 ? '' : 's'} · $totalBars bar${totalBars == 1 ? '' : 's'} · $tempo';
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'loop': loop,
        if (!drums) 'drums': false,
        if (!click) 'click': false,
        'sections': [for (final s in sections) s.toJson()],
      };

  factory Song.fromJson(Map<String, dynamic> j) => Song(
        id: j['id'] as String,
        name: (j['name'] as String?) ?? 'Untitled',
        loop: (j['loop'] as bool?) ?? false,
        drums: (j['drums'] as bool?) ?? true,
        click: (j['click'] as bool?) ?? true,
        sections: [
          for (final s in (j['sections'] as List? ?? const []))
            SongSection.fromJson(s as Map<String, dynamic>),
        ],
      );
}

String formatDuration(Duration d) {
  final s = d.inSeconds;
  return '${s ~/ 60}:${(s % 60).toString().padLeft(2, '0')}';
}

/// Which colour (an index into the section palette) each section gets. Sections with
/// the same name share a colour, so a song's repeated Verse or Chorus match; every
/// unnamed section gets a colour of its own.
List<int> sectionColorIndexes(List<SongSection> sections) {
  final seen = <String, int>{};
  var next = 0;
  return [
    for (final s in sections)
      () {
        final key = s.name.trim().toLowerCase();
        if (key.isEmpty) return next++;
        return seen.putIfAbsent(key, () => next++);
      }()
  ];
}
