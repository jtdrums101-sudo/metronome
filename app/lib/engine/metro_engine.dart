import 'dart:typed_data';

import '../drums/drum.dart';
import 'models.dart';

/// The app talks to audio only through this interface, so the UI can be
/// tested with a fake and the real implementation ([FfiEngine]) is swappable.
abstract class MetroEngine {
  /// Names of all available sounds, indexed by sound id.
  List<String> get soundNames;

  /// Adds a mono sample and returns its sound id (throws on failure).
  int loadSound(String name, Float32List samples, int sampleRate);

  /// Where (ms into the recording) a sound's perceived beat falls, e.g. a spoken
  /// word's vowel. The engine starts the sound that early so it lands on the beat.
  void setSoundAnchor(int soundId, double anchorMs);

  /// Voice counting. [wordIds][i] is the sound spoken on beat i+1. With [countInOnly] the
  /// counting (and [muteClick]) applies to the count-in alone; the song then has its plain click.
  void setVoice({
    required bool enabled,
    required double gain,
    required bool muteClick,
    required List<int> wordIds,
    bool countInOnly = false,
  });

  /// Section announcements. [wordIds] holds one engine sound id per [CueWord],
  /// in enum order (-1 = not available).
  void setCues({
    required bool enabled,
    required double gain,
    required List<int> wordIds,
  });

  /// Speak a section word now, for previews.
  void previewCue(CueWord cue);

  /// Speak one word now (index 0 = "one"), for previews.
  void previewVoice(int wordIndex);

  /// Maps each drum and hit strength to a loaded sound: `[drum.index * 3 + layer]` (-1 = none).
  void setDrumKit(List<int> soundIds);

  /// Turns the drums on or off for the song's sections. [clickOn] false mutes the click
  /// (the count-in and spoken counts are not affected).
  void setDrums({required bool enabled, required bool clickOn, double gain = 1});

  /// Defines pattern [id]: [Drum.values.length] rows of [steps] cells (0 off .. 3 loud), row after row.
  void setPattern(int id, int stepsPerBeat, int steps, Uint8List grid);

  /// The pattern [section] plays (-1 = none) and the one that replaces it on its last bar (-1 = none).
  void setSectionDrums(int section, int pattern, int fillPattern);

  /// Play one drum hit now (strength 1..3), for previews.
  void previewDrum(Drum drum, int strength);

  void setRole(SoundRole role, RoleSettings settings);
  void setSong(List<Section> sections, {bool loop = false});

  void start();

  /// Starts at [section] (0-based), always with at least one bar of count-in.
  void startAt(int section);

  /// While playing: go to [section] when the current bar ends, with a count-in.
  void jumpTo(int section);
  void stop();
  bool get isRunning;

  /// Play one hit of [role]'s current sound (works while stopped).
  void preview(SoundRole role);

  Position position();

  /// Renders the current song to an audio file and returns the number of frames.
  /// [bits]: WAV 16/24/32 (32 = float), FLAC 16/24. [channels] 1 or 2.
  /// Throws [EngineException] for endless songs, bad options or write errors.
  int exportAudio(
    String path, {
    required AudioFileFormat format,
    required int bits,
    int sampleRate = 48000,
    int channels = 2,
  });

  /// Renders the current song to a WAV file. Returns the number of frames.
  /// Throws [EngineException] for endless songs or write errors.
  int exportWav(String path, {int bits = 16});

  /// Approximate output buffer latency in milliseconds (0 if unknown).
  int get latencyMs;

  void dispose();
}
