/// Time-signature helpers.
library;

/// Common signatures offered as quick presets.
const meterPresets = <(int, int)>[
  (2, 4),
  (3, 4),
  (4, 4),
  (5, 4),
  (6, 8),
  (7, 8),
  (8, 8),
  (12, 8),
];

const allowedDenominators = [2, 4, 8, 16];

/// Ways to group the beats of an eighth/sixteenth-note meter, e.g. 7/8 as
/// 2+2+3. The first option is the default. Empty = no grouping (e.g. 4/4).
List<List<int>> groupingOptions(int num, int den) {
  if (den < 8) return const [];
  return switch (num) {
    5 => const [[3, 2], [2, 3]],
    6 => const [[3, 3]],
    7 => const [[2, 2, 3], [3, 2, 2], [2, 3, 2]],
    8 => const [[3, 3, 2], [2, 3, 3], [3, 2, 3]],
    9 => const [[3, 3, 3], [2, 2, 2, 3]],
    10 => const [[3, 3, 2, 2], [2, 2, 3, 3]],
    11 => const [[3, 3, 3, 2], [2, 3, 3, 3]],
    12 => const [[3, 3, 3, 3]],
    _ => const [],
  };
}

String groupingLabel(List<int> g) => g.join(' + ');

/// Classical tempo marking for a BPM value.
String tempoName(int bpm) {
  if (bpm < 40) return 'Grave';
  if (bpm < 60) return 'Largo';
  if (bpm < 66) return 'Larghetto';
  if (bpm < 76) return 'Adagio';
  if (bpm < 108) return 'Andante';
  if (bpm < 120) return 'Moderato';
  if (bpm < 156) return 'Allegro';
  if (bpm < 176) return 'Vivace';
  return 'Presto';
}
