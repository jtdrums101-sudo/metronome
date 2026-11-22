import 'package:flutter/material.dart';

import 'app.dart';
import 'engine/ffi_engine.dart';
import 'engine/metro_engine.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  MetroEngine? engine;
  String? error;
  try {
    engine = FfiEngine();
  } catch (e) {
    error = e.toString();
  }
  runApp(engine != null
      ? MetronomeApp(engine: engine)
      : StartupErrorApp(message: error!));
}

class StartupErrorApp extends StatelessWidget {
  const StartupErrorApp({super.key, required this.message});
  final String message;

  @override
  Widget build(BuildContext context) => MaterialApp(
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
