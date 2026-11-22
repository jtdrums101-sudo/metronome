import 'package:flutter/material.dart';

import 'engine/metro_engine.dart';
import 'state/metronome_controller.dart';
import 'ui/home_shell.dart';

class MetronomeApp extends StatefulWidget {
  const MetronomeApp({super.key, required this.engine});
  final MetroEngine engine;

  @override
  State<MetronomeApp> createState() => _MetronomeAppState();
}

class _MetronomeAppState extends State<MetronomeApp> {
  late final MetronomeController controller =
      MetronomeController(widget.engine);

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  ThemeData _theme(Brightness b) => ThemeData(
        useMaterial3: true,
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF9A6B3F), // warm woodblock brown
          brightness: b,
        ),
      );

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Metronome',
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        home: HomeShell(controller: controller),
      );
}
