/// Tunings and the note arithmetic the tuner needs.
library;

import 'dart:math' as math;

const _names = ['C', 'C#', 'D', 'D#', 'E', 'F', 'F#', 'G', 'G#', 'A', 'A#', 'B'];

/// "E2", "F#3": the name of a MIDI note number (60 = C4, 69 = A4).
String noteName(int midi) => '${_names[midi % 12]}${midi ~/ 12 - 1}';

/// Just the letter part: "E", "F#".
String noteLetter(int midi) => _names[midi % 12];

/// Frequency of a MIDI note in equal temperament, with A4 at [referenceHz].
double frequencyOfMidi(int midi, {double referenceHz = 440}) =>
    referenceHz * math.pow(2, (midi - 69) / 12).toDouble();

/// How far [frequency] is from [target], in cents (100 cents = one semitone).
double centsBetween(double frequency, double target) =>
    1200 * math.log(frequency / target) / math.ln2;

class Tuning {
  const Tuning(this.id, this.name, this.group, this.notes);

  final String id;
  final String name;
  final String group;

  /// MIDI notes of the strings, lowest (thickest) string first.
  final List<int> notes;

  int get stringCount => notes.length;

  /// "E A D G B E"
  String get summary => notes.map(noteLetter).join(' ');

  /// The same tuning moved by [semitones].
  List<int> shifted(int semitones) => [for (final n in notes) n + semitones];
}

const _e = [40, 45, 50, 55, 59, 64]; // E2 A2 D3 G3 B3 E4

List<int> _shift(List<int> n, int by) => [for (final x in n) x + by];

/// The tunings offered, in the order shown.
final List<Tuning> tunings = [
  Tuning('standard-e', 'Standard E', 'Guitar', _e),
  Tuning('eb', 'Half step down (E♭)', 'Guitar', _shift(_e, -1)),
  Tuning('standard-d', 'Standard D', 'Guitar', _shift(_e, -2)),
  Tuning('drop-d', 'Drop D', 'Guitar', [38, 45, 50, 55, 59, 64]),
  Tuning('drop-csharp', 'Drop C♯', 'Guitar', [37, 44, 49, 54, 58, 63]),
  Tuning('drop-c', 'Drop C', 'Guitar', [36, 43, 48, 53, 57, 62]),
  Tuning('drop-b', 'Drop B', 'Guitar', [35, 42, 47, 52, 56, 61]),
  Tuning('drop-a', 'Drop A', 'Guitar', [33, 40, 45, 50, 54, 59]),
  Tuning('dadgad', 'DADGAD', 'Guitar', [38, 45, 50, 55, 57, 62]),
  Tuning('open-g', 'Open G', 'Guitar', [38, 43, 50, 55, 59, 62]),
  Tuning('open-d', 'Open D', 'Guitar', [38, 45, 50, 54, 57, 62]),
  Tuning('open-e', 'Open E', 'Guitar', [40, 47, 52, 56, 59, 64]),
  Tuning('7-standard', '7-string standard', '7-string', [35, ..._e]),
  Tuning('7-drop-a', '7-string Drop A', '7-string', [33, 40, 45, 50, 55, 59, 64]),
  Tuning('bass', 'Bass standard', 'Bass', [28, 33, 38, 43]),
];

Tuning tuningById(String? id) => tunings.firstWhere((t) => t.id == id, orElse: () => tunings.first);

const minReferenceHz = 415.0;
const maxReferenceHz = 466.0;
