import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/playlists/playlist.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

/// A phone on its side: wide enough for the single-column layout, but short.
const landscape = Size(800, 360);

final songs = [
  for (var i = 0; i < 12; i++)
    Song(id: 's$i', name: 'Song $i', sections: const [SongSection(name: 'Verse', bars: 4)]),
];
final lists = [for (var i = 0; i < 12; i++) Playlist(id: 'p$i', name: 'List $i', songIds: const ['s0'])];

Future<void> pump(WidgetTester tester) async {
  tester.view.physicalSize = landscape;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MetronomeApp(
    engine: FakeEngine(),
    library: testLibrary,
    songRepository: MemorySongRepository(songs),
    playlistRepository: MemoryPlaylistRepository(lists),
  ));
  await tester.pumpAndSettle();
}

/// The visible screen's list (the tabs all stay built, the hidden ones are skipped).
double offsetOfFirstScrollable(WidgetTester tester) => tester
    .state<ScrollableState>(find.byType(Scrollable).hitTestable().first)
    .position
    .pixels;

/// Swipes up on the very left edge of the screen, far outside the centred column.
Future<void> swipeInLeftMargin(WidgetTester tester) async {
  await tester.dragFrom(const Offset(20, 130), const Offset(0, -100));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('every main screen scrolls from the side margins in landscape', (tester) async {
    await pump(tester);
    for (final tab in ['Metronome', 'Songs', 'Playlists', 'Settings']) {
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      expect(offsetOfFirstScrollable(tester), 0, reason: '$tab starts at the top');
      await swipeInLeftMargin(tester);
      expect(offsetOfFirstScrollable(tester), greaterThan(0), reason: '$tab scrolls from the left margin');
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('the content itself is still a centred column, not stretched', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    final tile = tester.getRect(find.text('Song 0'));
    expect(tile.left, greaterThan(120), reason: 'content starts inside the 560 px column');
    expect(tile.right, lessThan(680));
  });

  testWidgets('song editor and playlist editor scroll from the margins too', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song 0'));
    await tester.pumpAndSettle();
    await swipeInLeftMargin(tester); // must not throw; the editor is short
    expect(tester.takeException(), isNull);
    await tester.pageBack();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('List 0'));
    await tester.pumpAndSettle();
    await swipeInLeftMargin(tester);
    expect(offsetOfFirstScrollable(tester), greaterThan(0), reason: 'playlist editor scrolls from the margin');
  });
}
