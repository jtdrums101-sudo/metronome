import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/playlists/playlist.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

const a = Song(id: 'a', name: 'Alpha', sections: [SongSection(bars: 4, bpmStart: 120)]);
const b = Song(id: 'b', name: 'Bravo', sections: [SongSection(bars: 8, bpmStart: 100)]);

Future<(FakeEngine, MemoryPlaylistRepository)> pump(
  WidgetTester tester, {
  Size size = const Size(800, 2000),
  List<Playlist> lists = const [],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  final repo = MemoryPlaylistRepository(lists);
  await tester.pumpWidget(MetronomeApp(
    engine: engine,
    library: testLibrary,
    songRepository: MemorySongRepository([a, b]),
    playlistRepository: repo,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Playlists'));
  await tester.pumpAndSettle();
  return (engine, repo);
}

void main() {
  testWidgets('empty state offers to create the first playlist', (tester) async {
    await pump(tester, size: const Size(400, 800));
    expect(find.text('No playlists yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('create-first-playlist')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playlist-name')), findsOneWidget, reason: 'editor opened (phone: pushed)');
    expect(find.byKey(const Key('delete-playlist')), findsOneWidget);
  });

  testWidgets('phone: build a playlist, add songs, remove, pause settings', (tester) async {
    final (_, repo) = await pump(tester, size: const Size(400, 900),
        lists: const [Playlist(id: 'p', name: 'Gig')]);
    await tester.tap(find.byKey(const Key('playlist-p')));
    await tester.pumpAndSettle();
    expect(find.text('No songs yet'), findsOneWidget);

    await tester.tap(find.byKey(const Key('add-song')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choice-Alpha')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('add-song')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('choice-Bravo')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('remove-1')), findsOneWidget);
    expect(find.textContaining('2 songs'), findsOneWidget);

    await tester.tap(find.byKey(const Key('pause-more')));
    await tester.pump();
    expect(find.text('5 s pause'), findsOneWidget);
    await tester.tap(find.byKey(const Key('auto-advance')));
    await tester.pump();
    expect(find.byKey(const Key('pause-text')), findsNothing, reason: 'no pause when advancing by hand');

    await tester.tap(find.byKey(const Key('remove-0')));
    await tester.pump();
    expect(find.byKey(const Key('remove-1')), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 600));
    final saved = (await repo.load()).single;
    expect(saved.songIds, ['b']);
    expect(saved.autoAdvance, isFalse);
    expect(saved.pauseSeconds, 5);
  });

  testWidgets('playing shows status, next and stop', (tester) async {
    final (engine, _) = await pump(tester, size: const Size(400, 900),
        lists: const [Playlist(id: 'p', name: 'Gig', songIds: ['a', 'b'])]);
    await tester.tap(find.byKey(const Key('play-list-p')));
    await tester.pump();
    expect(engine.running, isTrue);
    await tester.tap(find.byKey(const Key('playlist-p')));
    await tester.pumpAndSettle();
    expect(find.text('Playing 1 of 2 · Alpha'), findsOneWidget);
    await tester.tap(find.byKey(const Key('run-next')));
    await tester.pump();
    expect(find.text('Playing 2 of 2 · Bravo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('stop-playlist')));
    await tester.pump();
    expect(engine.running, isFalse);
    expect(find.byKey(const Key('play-playlist')), findsOneWidget);
    await tester.tap(find.byKey(const Key('play-from-1')));
    await tester.pump();
    expect(find.text('Playing 2 of 2 · Bravo'), findsOneWidget);
    await tester.tap(find.byKey(const Key('stop-playlist')));
    await tester.pump();
  });

  testWidgets('wide: list and editor sit side by side', (tester) async {
    await pump(tester, size: const Size(1200, 900),
        lists: const [Playlist(id: 'p', name: 'Gig', songIds: ['a'])]);
    expect(find.byKey(const Key('no-selection')), findsOneWidget);
    await tester.tap(find.byKey(const Key('playlist-p')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('playlist-name')), findsOneWidget);
    expect(find.byKey(const Key('playlist-p')), findsOneWidget, reason: 'list still visible');
    await tester.enterText(find.byKey(const Key('playlist-name')), 'Friday');
    await tester.pump();
    expect(find.text('Friday'), findsWidgets);
    await tester.tap(find.byKey(const Key('delete-playlist')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete').last);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('no-selection')), findsOneWidget);
    expect(find.byKey(const Key('playlist-p')), findsNothing);
  });

  testWidgets('no overflow on a small phone with a long list', (tester) async {
    await pump(tester, size: const Size(360, 640), lists: const [
      Playlist(id: 'p', name: 'A rather long setlist name for Friday night', songIds: ['a', 'b', 'a', 'b', 'a']),
    ]);
    expect(tester.takeException(), isNull);
    await tester.tap(find.byKey(const Key('playlist-p')));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.drag(find.byType(ListView).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
  });
}
