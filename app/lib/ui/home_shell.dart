import 'package:flutter/material.dart';

import '../export/song_exporter.dart';
import '../state/drums_controller.dart';
import '../state/metronome_controller.dart';
import '../state/playlist_runner.dart';
import '../state/playlists_controller.dart';
import '../state/songs_controller.dart';
import '../tuner/tuner_controller.dart';
import 'app_backdrop.dart';
import 'breakpoints.dart';
import 'drums_page.dart';
import 'metronome_page.dart';
import 'playlists_page.dart';
import 'share_actions.dart';
import '../analysis/beat_analysis.dart';
import 'audio_song_page.dart' show AudioPicker;
import 'songs_page.dart';
import 'tuner_page.dart';
import 'sounds_page.dart';
import '../update/updater.dart';

/// Bottom navigation between the main areas. Play/Stop lives on the
/// metronome page only, so it can never be hit by accident elsewhere.
class HomeShell extends StatefulWidget {
  const HomeShell({
    required this.analyzer,
    required this.audioPicker,
    super.key,
    required this.controller,
    required this.drums,
    required this.songs,
    required this.playlists,
    required this.runner,
    required this.exporter,
    required this.share,
    this.tuner,
    this.updates,
  });
  final ShareActions share;

  /// Checks GitHub for a newer build at launch and offers it (Android and Windows).
  final UpdateController? updates;
  final AudioAnalyzer analyzer;
  final AudioPicker audioPicker;

  /// The guitar tuner (Android): adds a Tuner tab when present.
  final TunerController? tuner;
  final SongExporter exporter;
  final MetronomeController controller;
  final DrumsController drums;
  final SongsController songs;
  final PlaylistsController playlists;
  final PlaylistRunner runner;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;
  bool _announced = false;

  @override
  void initState() {
    super.initState();
    final u = widget.updates;
    if (u != null) {
      u.addListener(_onUpdate);
      u.check(quiet: true); // silent: only speaks up when there is a newer build
    }
  }

  @override
  void dispose() {
    widget.updates?.removeListener(_onUpdate);
    super.dispose();
  }

  void _onUpdate() {
    final u = widget.updates!;
    if (_announced || u.state != UpdateState.available || !mounted) return;
    _announced = true;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      key: const Key('update-snack'),
      duration: const Duration(seconds: 12),
      content: Text('Update available: build ${u.info!.build}'),
      action: SnackBarAction(label: 'Update', onPressed: u.install),
    ));
  }

  // Page order (the rail shows all of them; the phone bar shows the first three and More).
  static const _playlists = 3, _settings = 4, _tuner = 5; // the first three are Metronome, Songs, Drums

  /// The tuner listens through the microphone, so the metronome stops when it opens
  /// (its clicks would otherwise be heard as the note).
  void _select(int i) {
    if (i == _tuner && widget.controller.playing) widget.controller.stop();
    setState(() => _index = i);
  }

  /// Phone: the bar has Metronome, Songs, Drums and More; More lists the rest.
  Future<void> _openMore() async {
    final choice = await showModalBottomSheet<int>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) => SafeArea(
        child: SingleChildScrollView(
          child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              key: const Key('more-playlists'),
              leading: const Icon(Icons.playlist_play),
              title: const Text('Playlists'),
              selected: _index == _playlists,
              onTap: () => Navigator.pop(ctx, _playlists),
            ),
            if (widget.tuner != null)
              ListTile(
                key: const Key('more-tuner'),
                leading: const Icon(Icons.music_note),
                title: const Text('Tuner'),
                selected: _index == _tuner,
                onTap: () => Navigator.pop(ctx, _tuner),
              ),
            ListTile(
              key: const Key('more-settings'),
              leading: const Icon(Icons.settings),
              title: const Text('Settings'),
              selected: _index == _settings,
              onTap: () => Navigator.pop(ctx, _settings),
            ),
          ],
        ),
        ),
      ),
    );
    if (choice != null && mounted) _select(choice);
  }

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      MetronomePage(controller: widget.controller),
      SongsPage(
        songs: widget.songs,
        metronome: widget.controller,
        exporter: widget.exporter,
        share: widget.share,
        analyzer: widget.analyzer,
        pickAudio: widget.audioPicker,
      ),
      DrumsPage(drums: widget.drums, metronome: widget.controller, songs: widget.songs),
      PlaylistsPage(
        playlists: widget.playlists,
        songs: widget.songs,
        runner: widget.runner,
        share: widget.share,
        exporter: widget.exporter,
      ),
      SoundsPage(controller: widget.controller, updates: widget.updates),
      if (widget.tuner != null) TunerPage(controller: widget.tuner!, active: _index == _tuner),
    ];
    final destinations = [
      (Icons.timer_outlined, Icons.timer, 'Metronome'),
      (Icons.queue_music_outlined, Icons.queue_music, 'Songs'),
      (Icons.album_outlined, Icons.album, 'Drums'),
      (Icons.playlist_play_outlined, Icons.playlist_play, 'Playlists'),
      (Icons.settings_outlined, Icons.settings, 'Settings'),
      if (widget.tuner != null) (Icons.music_note_outlined, Icons.music_note, 'Tuner'),
    ];
    // phone bar: the first three pages and More (which opens the rest)
    final bar = [
      for (final d in destinations.take(3)) d,
      (Icons.more_horiz, Icons.more_horiz, 'More'),
    ];
    final body = IndexedStack(index: _index, children: pages);
    return LayoutBuilder(
      builder: (context, box) {
        if (box.maxWidth >= twoColumnBreakpoint) {
          // Windows and tablets: navigation on the left, content beside it.
          return Scaffold(
            body: AppBackdrop(
              child: SafeArea(
                child: Row(
                  children: [
                    NavigationRail(
                      key: const Key('nav-rail'),
                      selectedIndex: _index,
                      onDestinationSelected: _select,
                      labelType: NavigationRailLabelType.all,
                      minWidth: 80,
                      destinations: [
                        for (final (icon, selected, label) in destinations)
                          NavigationRailDestination(
                            icon: Icon(icon),
                            selectedIcon: Icon(selected),
                            label: Text(label),
                          ),
                      ],
                    ),
                    const VerticalDivider(width: 1),
                    Expanded(child: body),
                  ],
                ),
              ),
            ),
          );
        }
        return Scaffold(
          body: AppBackdrop(child: SafeArea(child: body)),
          bottomNavigationBar: NavigationBar(
            key: const Key('nav-bar'),
            selectedIndex: _index < 3 ? _index : 3,
            onDestinationSelected: (i) => i < 3 ? _select(i) : _openMore(),
            destinations: [
              for (final (icon, selected, label) in bar)
                NavigationDestination(
                  icon: Icon(icon),
                  selectedIcon: Icon(selected),
                  label: label,
                  tooltip: label == 'More' ? 'Playlists, tuner and settings' : null,
                ),
            ],
          ),
        );
      },
    );
  }
}
