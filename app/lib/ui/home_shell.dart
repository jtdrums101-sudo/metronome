import 'package:flutter/material.dart';

import '../export/song_exporter.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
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
    return Scaffold(
      body: SafeArea(child: IndexedStack(index: _index, children: pages)),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(
              icon: Icon(Icons.timer_outlined),
              selectedIcon: Icon(Icons.timer),
              label: 'Metronome'),
          NavigationDestination(
              icon: Icon(Icons.queue_music_outlined),
              selectedIcon: Icon(Icons.queue_music),
              label: 'Songs'),
          NavigationDestination(
              icon: Icon(Icons.playlist_play_outlined),
              selectedIcon: Icon(Icons.playlist_play),
              label: 'Playlists'),
          NavigationDestination(
              icon: Icon(Icons.graphic_eq),
              selectedIcon: Icon(Icons.graphic_eq),
              label: 'Sounds'),
        ],
      ),
    );
  }
}
