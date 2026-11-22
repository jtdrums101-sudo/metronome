import 'package:flutter/material.dart';

import '../export/song_exporter.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import 'breakpoints.dart';
import 'metronome_page.dart';
import 'placeholder_page.dart';
import 'songs_page.dart';
import 'sounds_page.dart';

/// Bottom navigation between the main areas. Play/Stop lives on the
/// metronome page only, so it can never be hit by accident elsewhere.
class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.controller,
    required this.songs,
    required this.exporter,
  });
  final SongExporter exporter;
  final MetronomeController controller;
  final SongsController songs;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    final pages = <Widget>[
      MetronomePage(controller: widget.controller),
      SongsPage(songs: widget.songs, metronome: widget.controller, exporter: widget.exporter),
      const PlaceholderPage(
        icon: Icons.playlist_play,
        title: 'Playlists',
        text: 'Order your songs into setlists and play them in sequence.',
      ),
      SoundsPage(controller: widget.controller),
    ];
    const destinations = [
      (Icons.timer_outlined, Icons.timer, 'Metronome'),
      (Icons.queue_music_outlined, Icons.queue_music, 'Songs'),
      (Icons.playlist_play_outlined, Icons.playlist_play, 'Playlists'),
      (Icons.graphic_eq, Icons.graphic_eq, 'Sounds'),
    ];
    final body = IndexedStack(index: _index, children: pages);
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth >= twoColumnBreakpoint) {
        // Windows and tablets: navigation on the left, content beside it.
        return Scaffold(
          body: SafeArea(
            child: Row(
              children: [
                NavigationRail(
                  key: const Key('nav-rail'),
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  minWidth: 80,
                  destinations: [
                    for (final (icon, selected, label) in destinations)
                      NavigationRailDestination(
                          icon: Icon(icon), selectedIcon: Icon(selected), label: Text(label)),
                  ],
                ),
                const VerticalDivider(width: 1),
                Expanded(child: body),
              ],
            ),
          ),
        );
      }
      return Scaffold(
        body: SafeArea(child: body),
        bottomNavigationBar: NavigationBar(
          key: const Key('nav-bar'),
          selectedIndex: _index,
          onDestinationSelected: (i) => setState(() => _index = i),
          destinations: [
            for (final (icon, selected, label) in destinations)
              NavigationDestination(icon: Icon(icon), selectedIcon: Icon(selected), label: label),
          ],
        ),
      );
    });
  }
}
