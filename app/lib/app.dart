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
import 'theme/app_theme.dart';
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
