import 'package:flutter/material.dart';

import '../export/song_exporter.dart';
import '../state/metronome_controller.dart';
import '../state/playlist_runner.dart';
import '../state/playlists_controller.dart';
import '../state/songs_controller.dart';
import '../tuner/tuner_controller.dart';
import 'app_backdrop.dart';
import 'breakpoints.dart';
import 'metronome_page.dart';
import 'playlists_page.dart';
import 'share_actions.dart';
import 'songs_page.dart';
import 'tuner_page.dart';
import 'sounds_page.dart';
import '../update/updater.dart';

/// Bottom navigation between the main areas. Play/Stop lives on the
/// metronome page only, so it can never be hit by accident elsewhere.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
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

  /// The guitar tuner (Android): adds a Tuner tab when present.
  final TunerController? tuner;
  final SongExporter exporter;
  final MetronomeController controller;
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

  /// The tuner listens through the microphone, so the metronome stops when it opens
  /// (its clicks would otherwise be heard as the note).
  void _select(int i) {
    final tunerIndex = widget.tuner == null ? -1 : 4;
    if (i == tunerIndex && widget.controller.playing) widget.controller.stop();
    setState(() => _index = i);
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
      ),
      PlaylistsPage(
        playlists: widget.playlists,
        songs: widget.songs,
        runner: widget.runner,
        share: widget.share,
        exporter: widget.exporter,
      ),
      SoundsPage(controller: widget.controller, updates: widget.updates),
      if (widget.tuner != null)
        TunerPage(controller: widget.tuner!, active: _index == 4),
    ];
    final destinations = [
      (Icons.timer_outlined, Icons.timer, 'Metronome'),
      (Icons.queue_music_outlined, Icons.queue_music, 'Songs'),
      (Icons.playlist_play_outlined, Icons.playlist_play, 'Playlists'),
      (Icons.settings_outlined, Icons.settings, 'Settings'),
      if (widget.tuner != null)
        (Icons.music_note_outlined, Icons.music_note, 'Tuner'),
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
            selectedIndex: _index,
            onDestinationSelected: _select,
            destinations: [
              for (final (icon, selected, label) in destinations)
                NavigationDestination(
                  icon: Icon(icon),
                  selectedIcon: Icon(selected),
                  label: label,
                ),
            ],
          ),
        );
      },
    );
  }
}
