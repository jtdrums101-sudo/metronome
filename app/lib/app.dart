import 'dart:io';

import 'package:flutter/material.dart';

import 'analysis/beat_analysis.dart';
import 'ui/audio_song_page.dart' show AudioPicker, pickAudioFile;
import 'drums/drum_kit.dart';
import 'drums/groove_library.dart';
import 'state/drums_controller.dart';
import 'engine/metro_engine.dart';
import 'engine/sound_library.dart';
import 'export/export_destination.dart';
import 'export/song_exporter.dart';
import 'platform/playback_keeper.dart';
import 'tuner/mic_permission.dart';
import 'tuner/pitch_source.dart';
import 'tuner/tuner_controller.dart';
import 'tuner/tuner_settings.dart';
import 'share/share_transport.dart';
import 'playlists/playlist_repository.dart';
import 'songs/song_repository.dart';
import 'state/metronome_controller.dart';
import 'state/playlist_runner.dart';
import 'state/playlists_controller.dart';
import 'state/settings_repository.dart';
import 'state/songs_controller.dart';
import 'theme/app_theme.dart';
import 'ui/home_shell.dart';
import 'ui/share_actions.dart';
import 'update/updater.dart';

class MetronomeApp extends StatefulWidget {
  const MetronomeApp({
    super.key,
    required this.engine,
    required this.library,
    this.voice = const VoiceLibrary([]),
    this.cues = const CueLibrary([]),
    this.drumKit = DrumKit.none,
    this.grooves,
    this.jamRepository,
    this.analyzer,
    this.audioPicker,
    this.keeper = const NoopPlaybackKeeper(),
    this.songRepository,
    this.playlistRepository,
    this.settingsRepository,
    this.exportDestination = const FilePickerDestination(),
    this.exportTempDir,
    this.shareTransport = const SystemShareTransport(),
    this.pitchSource,
    this.microphone = const SystemMicrophonePermission(),
    this.tunerSettings,
    this.enableTuner,
    this.tunerClock,
    this.updates,
  });
  final MetroEngine engine;
  final SoundLibrary library;
  final VoiceLibrary voice;
  final CueLibrary cues;
  final DrumKit drumKit;

  /// The drum grooves (null = the built-in ones only, nothing saved).
  final GrooveLibrary? grooves;

  /// Where the Drums tab's own arrangement is kept (null = not saved).
  final JamRepository? jamRepository;

  /// Finds beats in audio files (tests pass a fake; the app uses the native core).
  final AudioAnalyzer? analyzer;
  final AudioPicker? audioPicker;
  final PlaybackKeeper keeper;

  /// Where songs are stored; defaults to an in-memory store (tests).
  final SongRepository? songRepository;

  /// Where playlists are stored; defaults to an in-memory store (tests).
  final PlaylistRepository? playlistRepository;

  /// Where the user's settings are saved; none by default (tests).
  final SettingsRepository? settingsRepository;

  /// Where exported files are saved (the system save dialog by default).
  final ExportDestination exportDestination;

  /// Folder for temporary renders; defaults to the system temp folder.
  final Future<Directory> Function()? exportTempDir;

  /// How songs and playlists are shared and imported (share sheet / save dialog / file picker).
  final ShareTransport shareTransport;

  /// Where the guitar tuner gets its pitch from (the microphone, via the core).
  final PitchSource? pitchSource;
  final MicrophonePermission microphone;
  final TunerSettingsRepository? tunerSettings;

  /// Show the Tuner tab. By default: on Android, when there is a pitch source.
  final bool? enableTuner;

  /// The tuner's clock (tests use a fake one; the app uses the real time).
  final Duration Function()? tunerClock;

  /// The in-app updater (Android and Windows builds); none in tests.
  final UpdateController? updates;

  @override
  State<MetronomeApp> createState() => _MetronomeAppState();
}

class _MetronomeAppState extends State<MetronomeApp> {
  late final MetronomeController controller =
      MetronomeController(widget.engine, widget.library,
          voice: widget.voice,
          cues: widget.cues,
          drumKit: widget.drumKit,
          grooves: widget.grooves,
          keeper: widget.keeper,
          settings: widget.settingsRepository)
        ..restore()
        ..grooves.restore();
  late final DrumsController drums =
      DrumsController(controller, repository: widget.jamRepository)..restore();
  late final SongExporter exporter = SongExporter(
    controller: controller,
    destination: widget.exportDestination,
    tempDir: widget.exportTempDir,
  );
  late final SongsController songs =
      SongsController(widget.songRepository ?? MemorySongRepository())..load();
  late final PlaylistsController playlists =
      PlaylistsController(songs, widget.playlistRepository ?? MemoryPlaylistRepository())..load();
  late final TunerController? tuner = (widget.enableTuner ?? (Platform.isAndroid && widget.pitchSource != null)) &&
          widget.pitchSource != null
      ? TunerController(
          source: widget.pitchSource!,
          permission: widget.microphone,
          settings: widget.tunerSettings,
          clock: widget.tunerClock,
        )
      : null;
  late final ShareActions share =
      ShareActions(songs: songs, playlists: playlists, transport: widget.shareTransport);
  late final PlaylistRunner runner =
      PlaylistRunner(controller: controller, songs: songs, playlists: playlists);

  @override
  void dispose() {
    tuner?.dispose();
    widget.pitchSource?.dispose();
    runner.dispose();
    playlists.flush();
    playlists.dispose();
    songs.flush();
    songs.dispose();
    controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'MetronomeX',
        debugShowCheckedModeBanner: false,
        theme: buildTheme(Brightness.light),
        darkTheme: buildTheme(Brightness.dark),
        themeMode: ThemeMode.dark, // dark by default; a toggle can come later
        home: HomeShell(
            controller: controller,
            drums: drums,
            songs: songs,
            playlists: playlists,
            runner: runner,
            exporter: exporter,
            share: share,
            tuner: tuner,
            analyzer: widget.analyzer ?? FfiAudioAnalyzer(),
            audioPicker: widget.audioPicker ?? pickAudioFile,
            updates: widget.updates),
      );
}
