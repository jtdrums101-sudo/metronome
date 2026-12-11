/// A groove: one bar (or a few) of drum hits on a step grid.
library;

import 'dart:typed_data';

import 'drum.dart';

const maxGrooveSteps = 128;

// Top-level so `num` still means the number type (Groove has a field called num).
int? _asInt(Object? v) => v is num ? v.toInt() : null;

class Groove {
  Groove({
    required this.id,
    required this.name,
    this.stepsPerBeat = 4,
    required this.steps,
    required Map<Drum, List<int>> hits,
    this.num = 4,
    this.den = 4,
    this.isFill = false,
    this.builtIn = false,
    this.note = '',
  }) : hits = {
          for (final e in hits.entries)
            if (e.value.any((v) => v > 0)) e.key: _fit(e.value, steps),
        };

  /// Builds a groove from text rows, one per drum, one character per step:
  /// `.` off, `o` soft, `x` normal, `X` loud. Spaces are ignored, so a row can be
  /// written in groups: `'X... x... X... x...'`.
  factory Groove.rows({
    required String id,
    required String name,
    required Map<Drum, String> rows,
    int stepsPerBeat = 4,
    int num = 4,
    int den = 4,
    bool isFill = false,
    bool builtIn = false,
    String note = '',
  }) {
    final cleaned = {for (final e in rows.entries) e.key: e.value.replaceAll(' ', '')};
    final steps = cleaned.values.fold<int>(0, (a, r) => r.length > a ? r.length : a);
    return Groove(
      id: id,
      name: name,
      stepsPerBeat: stepsPerBeat,
      steps: steps,
      num: num,
      den: den,
      isFill: isFill,
      builtIn: builtIn,
      note: note,
      hits: {
        for (final e in cleaned.entries)
          e.key: [
            for (var i = 0; i < steps; i++)
              i < e.value.length
                  ? switch (e.value[i]) {
                      'o' => hitSoft,
                      'x' => hitNormal,
                      'X' => hitLoud,
                      _ => hitOff,
                    }
                  : hitOff,
          ],
      },
    );
  }

  static List<int> _fit(List<int> v, int steps) => [
        for (var i = 0; i < steps; i++) i < v.length ? v[i].clamp(0, 3) : 0,
      ];

  final String id;
  final String name;
  final int stepsPerBeat;
  final int steps;

  /// The time signature the groove was written for (the grid length is [steps]).
  final int num, den;

  /// A fill replaces the groove on a section's last bar.
  final bool isFill;
  final bool builtIn;
  final String note;

  /// Only the drums that are hit somewhere. Each list has [steps] entries, 0..3.
  final Map<Drum, List<int>> hits;

  /// How many beats the grid covers.
  double get beats => steps / stepsPerBeat;

  /// True when the grid is exactly one bar of [num]/[den] (so it neither repeats nor is cut).
  bool fitsMeter(int sectionNum) => steps == sectionNum * stepsPerBeat;

  int hit(Drum d, int step) {
    final row = hits[d];
    return row == null || step < 0 || step >= steps ? hitOff : row[step];
  }

  Groove withHit(Drum d, int step, int strength) {
    final row = List<int>.of(hits[d] ?? List<int>.filled(steps, 0));
    row[step] = strength.clamp(0, 3);
    return copyWith(hits: {...hits, d: row});
  }

  Groove copyWith({
    String? id,
    String? name,
    int? stepsPerBeat,
    int? steps,
    int? num,
    int? den,
    bool? isFill,
    bool? builtIn,
    String? note,
    Map<Drum, List<int>>? hits,
  }) =>
      Groove(
        id: id ?? this.id,
        name: name ?? this.name,
        stepsPerBeat: stepsPerBeat ?? this.stepsPerBeat,
        steps: steps ?? this.steps,
        num: num ?? this.num,
        den: den ?? this.den,
        isFill: isFill ?? this.isFill,
        builtIn: builtIn ?? this.builtIn,
        note: note ?? this.note,
        hits: hits ?? this.hits,
      );

  /// The same pattern on a different grid, keeping every hit at the same moment in the beat:
  /// going from sixteenths to eighths keeps the hits on the eighths. A hit that falls between
  /// the new grid's steps (eighths to triplets, say) cannot be kept and is dropped.
  Groove regrid(int newStepsPerBeat, int newSteps) {
    final out = <Drum, List<int>>{};
    for (final e in hits.entries) {
      final row = List<int>.filled(newSteps, 0);
      for (var i = 0; i < steps; i++) {
        final v = e.value[i];
        if (v == 0) continue;
        final scaled = i * newStepsPerBeat;
        if (scaled % stepsPerBeat != 0) continue;
        final j = scaled ~/ stepsPerBeat;
        if (j < newSteps) row[j] = v;
      }
      out[e.key] = row;
    }
    return copyWith(stepsPerBeat: newStepsPerBeat, steps: newSteps, hits: out);
  }

  /// The engine's grid: [Drum.values.length] rows of [steps] cells, row after row.
  Uint8List toGrid() {
    final g = Uint8List(Drum.values.length * steps);
    for (final e in hits.entries) {
      g.setRange(e.key.index * steps, e.key.index * steps + steps, e.value);
    }
    return g;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'stepsPerBeat': stepsPerBeat,
        'steps': steps,
        'num': num,
        'den': den,
        if (isFill) 'fill': true,
        if (note.isNotEmpty) 'note': note,
        'hits': {for (final e in hits.entries) e.key.kitId: e.value.join()},
      };

  factory Groove.fromJson(Map<String, dynamic> j) {
    int i(String k, int f) => _asInt(j[k]) ?? f;
    final steps = i('steps', 16).clamp(1, maxGrooveSteps);
    final rows = <Drum, List<int>>{};
    final raw = j['hits'];
    if (raw is Map) {
      for (final d in Drum.values) {
        final s = raw[d.kitId];
        if (s is String) {
          rows[d] = [for (final c in s.split('')) (int.tryParse(c) ?? 0).clamp(0, 3)];
        }
      }
    }
    return Groove(
      id: j['id'] as String,
      name: (j['name'] as String?) ?? 'Groove',
      stepsPerBeat: i('stepsPerBeat', 4).clamp(1, 12),
      steps: steps,
      num: i('num', 4).clamp(1, 32),
      den: i('den', 4),
      isFill: j['fill'] == true,
      note: (j['note'] as String?) ?? '',
      hits: rows,
    );
  }
}
