import 'package:flutter/material.dart';

import 'app.dart';
import 'engine/ffi_engine.dart';
import 'engine/metro_engine.dart';
import 'engine/sound_library.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  MetroEngine? engine;
  SoundLibrary? library;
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
  } catch (e) {
    error = e.toString();
  }
  runApp(engine != null && library != null
      ? MetronomeApp(engine: engine, library: library)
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
