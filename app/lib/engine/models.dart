/// Plain data types shared between the UI and the audio engine.
library;

/// The five sound slots. Order matches METRO_ROLE_* in core/include/metronome.h.
enum SoundRole {
  accent('Accent', 'First beat of every bar'),
  beat('Beat', 'Regular beats'),
  sub('Subdivision', 'Ticks between beats'),
  countInAccent('Count-in accent', 'First beat of the count-in'),
  countInBeat('Count-in beat', 'Other beats of the count-in');

  const SoundRole(this.label, this.hint);
  final String label;
  final String hint;
}

/// Section names the voice can announce. Order matches the cue words in the
/// engine (METRO_CUE_WORDS); [key] is what songs store and library.json uses.
enum CueWord {
  intro('Intro'),
  verse('Verse'),
  preChorus('Pre-chorus'),
  chorus('Chorus'),
  bridge('Bridge'),
  solo('Solo'),
  breakSection('Break'),
  fill('Fill'),
  outro('Outro'),
  end('End'),
  // added later, so they come last: songs store the name and the engine counts from 1
  riff('Riff'),
  breakdown('Breakdown'),
  turnaround('Turnaround');

  const CueWord(this.label);
  final String label;
  String get key => name;

  static CueWord? fromKey(String? key) {
    for (final c in values) {
      if (c.name == key) return c;
    }
    return null;
  }
}

/// Audio file types the engine can render a song to.
enum AudioFileFormat { wav, flac }

/// Sound choice plus pitch / decay / volume for one [SoundRole].
class RoleSettings {
  const RoleSettings({
    required this.soundId,
    this.semitones = 0,
    this.decayMs = 0,
    this.gain = 1,
  });

  final int soundId;

  /// -24..24 semitones.
  final double semitones;

  /// Time to fade by 20 dB in milliseconds. 0 = the sound's natural decay.
  final double decayMs;

  /// 0..2 (1 = unity).
  final double gain;

  RoleSettings copyWith({
    int? soundId,
    double? semitones,
    double? decayMs,
    double? gain,
  }) => RoleSettings(
    soundId: soundId ?? this.soundId,
    semitones: semitones ?? this.semitones,
    decayMs: decayMs ?? this.decayMs,
    gain: gain ?? this.gain,
  );

  @override
  bool operator ==(Object other) =>
      other is RoleSettings &&
      other.soundId == soundId &&
      other.semitones == semitones &&
      other.decayMs == decayMs &&
      other.gain == gain;

  @override
  int get hashCode => Object.hash(soundId, semitones, decayMs, gain);
}

/// One song section. Mirrors MetroSection in the C API.
class Section {
  const Section({
    this.bars = 0,
    required this.bpmStart,
    double? bpmEnd,
    this.num = 4,
    this.den = 4,
    this.subdiv = 1,
    this.countInBars = 0,
    this.groups = const [],
    this.cue,
  }) : bpmEnd = bpmEnd ?? bpmStart;

  /// Announced by voice shortly before this section starts.
  final CueWord? cue;

  /// 0 = repeat forever (last section only).
  final int bars;
  final double bpmStart;
  final double bpmEnd;
  final int num;
  final int den;
  final int subdiv;
  final int countInBars;

  /// Odd-meter grouping, e.g. [2, 2, 3] for 7/8. Must sum to [num] or it is ignored.
  final List<int> groups;
}

/// Where the engine currently is in the song.
class Position {
  const Position({
    this.section = 0,
    this.bar = 0,
    this.beat = 0,
    this.countIn = false,
    this.finished = false,
    this.bpm = 0,
  });

  final int section;
  final int bar;
  final int beat;
  final bool countIn;
  final bool finished;
  final double bpm;

  @override
  bool operator ==(Object other) =>
      other is Position &&
      other.section == section &&
      other.bar == bar &&
      other.beat == beat &&
      other.countIn == countIn &&
      other.finished == finished &&
      other.bpm == bpm;

  @override
  int get hashCode => Object.hash(section, bar, beat, countIn, finished, bpm);
}

class EngineException implements Exception {
  EngineException(this.message);
  final String message;
  @override
  String toString() => 'EngineException: $message';
}
