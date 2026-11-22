import 'dart:io';

import 'package:flutter/material.dart';

import 'engine/metro_engine.dart';
import 'engine/sound_library.dart';
import 'export/export_destination.dart';
import 'export/song_exporter.dart';
import 'platform/playback_keeper.dart';
import 'songs/song_repository.dart';
import 'state/metronome_controller.dart';
import 'state/songs_controller.dart';
import 'ui/home_shell.dart';

class MetronomeApp extends StatefulWidget {
  const MetronomeApp({
    super.key,
    required this.engine,
    required this.library,
    this.voice = const VoiceLibrary([]),
    this.cues = const CueLibrary([]),
    this.keeper = const NoopPlaybackKeeper(),
    this.songRepository,
    this.exportDestination = const FilePickerDestination(),
    this.exportTempDir,
  });
  final MetroEngine engine;
  final SoundLibrary library;
  final VoiceLibrary voice;
  final CueLibrary cues;
  final PlaybackKeeper keeper;

  /// Where songs are stored; defaults to an in-memory store (tests).
  final SongRepository? songRepository;

  /// Where exported files are saved (the system save dialog by default).
  final ExportDestination exportDestination;

  /// Folder for temporary renders; defaults to the system temp folder.
  final Future<Directory> Function()? exportTempDir;

  @override
  State<MetronomeApp> createState() => _MetronomeAppState();
}

class _MetronomeAppState extends State<MetronomeApp> {
  late final MetronomeController controller =
      MetronomeController(widget.engine, widget.library,
          voice: widget.voice, cues: widget.cues, keeper: widget.keeper);
  late final SongExporter exporter = SongExporter(
    controller: controller,
    destination: widget.exportDestination,
    tempDir: widget.exportTempDir,
  );
  late final SongsController songs =
      SongsController(widget.songRepository ?? MemorySongRepository())..load();

  @override
  void dispose() {
    songs.flush();
    songs.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Metronome',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: ThemeMode.dark, // dark by default; a toggle can come later
        home: HomeShell(controller: controller, songs: songs, exporter: exporter),
      );
}

const _seed = Color(0xFFD9944A); // warm woodblock amber

ThemeData buildTheme(Brightness brightness) {
  var cs = ColorScheme.fromSeed(seedColor: _seed, brightness: brightness);
  if (brightness == Brightness.dark) {
    // Near-black surfaces with an amber accent.
    cs = cs.copyWith(
      surface: const Color(0xFF0D0D0F),
      surfaceContainerLowest: const Color(0xFF08080A),
      surfaceContainerLow: const Color(0xFF121214),
      surfaceContainer: const Color(0xFF18181B),
      surfaceContainerHigh: const Color(0xFF202024),
      surfaceContainerHighest: const Color(0xFF2A2A2F),
      primary: const Color(0xFFE8A64F),
      onPrimary: const Color(0xFF2B1A00),
      primaryContainer: const Color(0xFF4A3414),
      onPrimaryContainer: const Color(0xFFFFDDB3),
      secondaryContainer: const Color(0xFF2B2822),
      onSecondaryContainer: const Color(0xFFEADFD0),
      tertiary: const Color(0xFF5CC8B8), // count-in highlight
      outline: const Color(0xFF6E6A63),
      outlineVariant: const Color(0xFF34322E),
    );
  }
  return ThemeData(
    useMaterial3: true,
    colorScheme: cs,
    scaffoldBackgroundColor: cs.surface,
    cardTheme: CardThemeData(
      color: cs.surfaceContainer,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant),
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: cs.surfaceContainerLowest,
      indicatorColor: cs.primaryContainer,
    ),
  );
}
