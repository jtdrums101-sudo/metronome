import 'dart:typed_data';

import 'models.dart';

/// The app talks to audio only through this interface, so the UI can be
/// tested with a fake and the real implementation ([FfiEngine]) is swappable.
abstract class MetroEngine {
  /// Names of all available sounds, indexed by sound id.
  List<String> get soundNames;

  /// Adds a mono sample and returns its sound id (throws on failure).
  int loadSound(String name, Float32List samples, int sampleRate);

  void setRole(SoundRole role, RoleSettings settings);
  void setSong(List<Section> sections, {bool loop = false});

  void start();
  void stop();
  bool get isRunning;

  /// Play one hit of [role]'s current sound (works while stopped).
  void preview(SoundRole role);

  Position position();

  /// Renders the current song to a WAV file. Returns the number of frames.
  /// Throws [EngineException] for endless songs or write errors.
  int exportWav(String path, {int bits = 16});

  /// Approximate output buffer latency in milliseconds (0 if unknown).
  int get latencyMs;

  void dispose();
}
