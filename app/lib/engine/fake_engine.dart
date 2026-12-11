import 'dart:io';
import 'dart:typed_data';

import '../drums/drum.dart';
import 'metro_engine.dart';
import 'models.dart';

/// In-memory engine for widget/controller tests. Records every call.
class FakeEngine implements MetroEngine {
  final Map<SoundRole, RoleSettings> roles = {};
  List<Section> song = const [];
  bool loop = false;
  bool running = false;
  int startCount = 0;
  final List<SoundRole> previews = [];
  Position pos = const Position();
  bool disposed = false;

  final List<String> names = ['Placeholder A', 'Placeholder B'];
  final List<int> loadedLengths = [];

  @override
  List<String> get soundNames => names;

  @override
  int loadSound(String name, Float32List samples, int sampleRate) {
    names.add(name);
    loadedLengths.add(samples.length);
    return names.length - 1;
  }

  final Map<int, double> anchors = {};
  bool voiceEnabled = false;
  bool voiceCountInOnly = false;
  double voiceGain = 1;
  bool voiceMuteClick = false;
  List<int> voiceWords = const [];
  final List<int> voicePreviews = [];

  @override
  void setSoundAnchor(int soundId, double anchorMs) =>
      anchors[soundId] = anchorMs;

  @override
  void setVoice({
    required bool enabled,
    required double gain,
    required bool muteClick,
    required List<int> wordIds,
    bool countInOnly = false,
  }) {
    voiceCountInOnly = countInOnly;
    voiceEnabled = enabled;
    voiceGain = gain;
    voiceMuteClick = muteClick;
    voiceWords = wordIds;
  }

  bool cuesEnabled = false;
  double cuesGain = 1;
  List<int> cueWords = const [];
  final List<CueWord> cuePreviews = [];

  @override
  void setCues({
    required bool enabled,
    required double gain,
    required List<int> wordIds,
  }) {
    cuesEnabled = enabled;
    cuesGain = gain;
    cueWords = wordIds;
  }

  @override
  void previewCue(CueWord cue) => cuePreviews.add(cue);

  @override
  void previewVoice(int wordIndex) => voicePreviews.add(wordIndex);

  List<int> drumKit = const [];
  bool drumsEnabled = false;
  bool drumsClickOn = true;
  double drumsGain = 1;
  final Map<int, ({int stepsPerBeat, int steps, Uint8List grid})> patterns = {};
  final Map<int, ({int pattern, int fill})> sectionDrums = {};
  final List<({Drum drum, int strength})> drumPreviews = [];

  @override
  void setDrumKit(List<int> soundIds) => drumKit = soundIds;

  @override
  void setDrums({required bool enabled, required bool clickOn, double gain = 1}) {
    drumsEnabled = enabled;
    drumsClickOn = clickOn;
    drumsGain = gain;
  }

  @override
  void setPattern(int id, int stepsPerBeat, int steps, Uint8List grid) =>
      patterns[id] = (stepsPerBeat: stepsPerBeat, steps: steps, grid: grid);

  @override
  void setSectionDrums(int section, int pattern, int fillPattern) =>
      sectionDrums[section] = (pattern: pattern, fill: fillPattern);

  @override
  void previewDrum(Drum drum, int strength) => drumPreviews.add((drum: drum, strength: strength));

  @override
  void setRole(SoundRole role, RoleSettings settings) => roles[role] = settings;

  @override
  void setSong(List<Section> sections, {bool loop = false}) {
    song = sections;
    this.loop = loop;
  }

  @override
  void start() {
    startedAt = null;
    jumpedTo = null;
    running = true;
    startCount++;
  }

  /// Section the engine was started at / last asked to jump to (tests).
  int? startedAt;
  int? jumpedTo;

  @override
  void startAt(int section) {
    start();
    startedAt = section;
  }

  @override
  void jumpTo(int section) => jumpedTo = section;

  @override
  void stop() => running = false;

  @override
  bool get isRunning => running;

  @override
  void preview(SoundRole role) => previews.add(role);

  @override
  Position position() => pos;

  /// The most recent export request, so tests can check what the UI asked for.
  ({AudioFileFormat format, int bits, int sampleRate, int channels})?
  lastExport;
  String? exportError;

  @override
  int exportAudio(
    String path, {
    required AudioFileFormat format,
    required int bits,
    int sampleRate = 48000,
    int channels = 2,
  }) {
    if (exportError != null) throw EngineException(exportError!);
    lastExport = (
      format: format,
      bits: bits,
      sampleRate: sampleRate,
      channels: channels,
    );
    File(path).writeAsBytesSync(List<int>.filled(1000, 7));
    return 96000;
  }

  @override
  int exportWav(String path, {int bits = 16}) =>
      exportAudio(path, format: AudioFileFormat.wav, bits: bits);

  @override
  int get latencyMs => 0;

  @override
  void dispose() => disposed = true;
}
