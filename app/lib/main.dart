import 'dart:io';

import 'package:flutter/material.dart';

import 'app.dart';
import 'engine/ffi_engine.dart';
import 'engine/metro_engine.dart';
import 'engine/sound_library.dart';
import 'platform/playback_keeper.dart';
import 'playlists/playlist_repository.dart';
import 'songs/song_repository.dart';
import 'tuner/pitch_source.dart';
import 'tuner/tuner_settings.dart';
import 'theme/app_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MetroEngine? engine;
  SoundLibrary? library;
  var voice = const VoiceLibrary([]);
  var cues = const CueLibrary([]);
  PitchSource? pitch;
  String? error;
  try {
    engine = FfiEngine();
    try {
      library = await SoundLibrary.load(engine);
    } catch (e) {
      // Recordings missing or unreadable: fall back to the built-in sounds
      // so the metronome still works.
      debugPrint('Sound library failed to load: $e');
      library = SoundLibrary.fromEngine(engine);
    }
    try {
      voice = await VoiceLibrary.load(engine);
    } catch (e) {
      debugPrint('Voice library failed to load: $e'); // metronome works without it
    }
    try {
      cues = await CueLibrary.load(engine);
    } catch (e) {
      debugPrint('Cue library failed to load: $e');
    }
    if (Platform.isAndroid) {
      try {
        pitch = FfiPitchSource(); // the guitar tuner (Android); opens the microphone only when used
      } catch (e) {
        debugPrint('Tuner unavailable: $e'); // everything else works without it
      }
    }
  } catch (e) {
    error = e.toString();
  }
  runApp(engine != null && library != null
      ? MetronomeApp(
          engine: engine,
          library: library,
          voice: voice,
          cues: cues,
          keeper: Platform.isAndroid ? AndroidPlaybackKeeper() : const NoopPlaybackKeeper(),
          songRepository: FileSongRepository(),
          playlistRepository: FilePlaylistRepository(),
          pitchSource: pitch,
          tunerSettings: FileTunerSettingsRepository(),
        )
      : StartupErrorApp(message: error ?? 'Unknown error'));
}

class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
        theme: buildTheme(Brightness.dark),
        home: Scaffold(
          body: Center(
            child: Padding(
              padding: const EdgeInsets.all(24),
              child: Text(
                'The audio engine could not start.\n\n$message',
                textAlign: TextAlign.center,
              ),
            ),
          ),
        ),
      );
}
