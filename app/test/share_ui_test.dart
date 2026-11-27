import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/playlists/playlist.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/share/share_bundle.dart';
import 'package:metronome_app/share/share_transport.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

const a = Song(id: 'a', name: 'Alpha', sections: [SongSection(name: 'Verse', bars: 4, bpmStart: 100)]);
const b = Song(id: 'b', name: 'Bravo', sections: [SongSection(name: 'Intro', bars: 2, bpmStart: 90)]);
const gig = Playlist(id: 'p', name: 'Gig', songIds: ['a', 'b']);

class Rig {
  Rig(this.tester, this.transport, this.songs, this.lists);
  final WidgetTester tester;
  final MemoryShareTransport transport;
  final MemorySongRepository songs;
  final MemoryPlaylistRepository lists;
}

Future<Rig> pump(
  WidgetTester tester, {
  Size size = const Size(400, 900),
  List<Song> songs = const [a, b],
  List<Playlist> lists = const [gig],
  String tab = 'Songs',
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final transport = MemoryShareTransport();
  final sr = MemorySongRepository(songs);
  final pr = MemoryPlaylistRepository(lists);
  await tester.pumpWidget(MetronomeApp(
    engine: FakeEngine(),
    library: testLibrary,
    songRepository: sr,
    playlistRepository: pr,
    shareTransport: transport,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text(tab));
  await tester.pumpAndSettle();
  return Rig(tester, transport, sr, pr);
}

Uint8List fileOf(ShareBundle b) => b.toBytes();

Future<void> menu(WidgetTester tester, String item) async {
  // A phone with nothing yet shows an "Import from file…" button instead of the menu.
  final empty = find.byKey(const Key('import-empty'));
  if (item == 'Import from file…' && empty.evaluate().isNotEmpty) {
    await tester.tap(empty);
    await tester.pumpAndSettle();
    return;
  }
  await tester.tap(find.byKey(const Key('transfer-menu')));
  await tester.pumpAndSettle();
  await tester.tap(find.text(item));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a song is shared from its menu as a .metro file', (tester) async {
    final r = await pump(tester);
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share…'));
    await tester.pumpAndSettle();
    expect(r.transport.sent.keys, ['Alpha.metro']);
    final back = ShareBundle.parse(r.transport.sent['Alpha.metro']!);
    expect(back.songs.single.id, 'a');
    expect(back.playlists, isEmpty);
    expect(find.text('Shared Alpha.metro'), findsOneWidget);
  });

  testWidgets('a playlist is shared with its songs', (tester) async {
    final r = await pump(tester, tab: 'Playlists');
    await tester.tap(find.byTooltip('More').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Share…'));
    await tester.pumpAndSettle();
    final back = ShareBundle.parse(r.transport.sent['Gig.metro']!);
    expect(back.playlists.single.id, 'p');
    expect(back.songs.map((s) => s.id), ['a', 'b']);
  });

  testWidgets('everything can be shared from the menu, on both tabs', (tester) async {
    final r = await pump(tester);
    await menu(tester, 'Share everything…');
    final name = r.transport.sent.keys.single;
    expect(name, startsWith('Metronomex 20'));
    expect(name, endsWith('.metro'));
    final back = ShareBundle.parse(r.transport.sent[name]!);
    expect(back.songs.length, 2);
    expect(back.playlists.length, 1);
  });

  testWidgets('backing out of the share sheet shows nothing', (tester) async {
    final r = await pump(tester);
    r.transport.cancelSend = true;
    await menu(tester, 'Share everything…');
    expect(find.textContaining('Shared'), findsNothing);
    expect(r.transport.sent, isEmpty);
  });

  testWidgets('a failed share says so', (tester) async {
    final r = await pump(tester);
    r.transport.failWith = 'no room';
    await menu(tester, 'Share everything…');
    expect(find.textContaining('Could not share'), findsOneWidget);
  });

  testWidgets('nothing to share is said plainly', (tester) async {
    final r = await pump(tester, size: const Size(1200, 900), songs: const [], lists: const []);
    await menu(tester, 'Share everything…');
    expect(find.text('There is nothing to share yet.'), findsOneWidget);
    expect(r.transport.sent, isEmpty);
  });

  testWidgets('importing onto an empty device adds everything and saves it', (tester) async {
    final r = await pump(tester, songs: const [], lists: const []);
    r.transport.toPick =
        PickedFile(name: 'gig.metro', bytes: fileOf(const ShareBundle(songs: [a, b], playlists: [gig])));
    await menu(tester, 'Import from file…');
    expect(find.byKey(const Key('import-dialog')), findsOneWidget);
    expect(find.text('2 new songs'), findsOneWidget);
    expect(find.text('1 new playlist'), findsOneWidget);
    expect(find.byKey(const Key('conflict-choice')), findsNothing, reason: 'nothing to decide');
    await tester.tap(find.byKey(const Key('import-confirm')));
    await tester.pumpAndSettle();
    expect(find.text('Added 2 songs and 1 playlist.'), findsOneWidget);
    expect(find.text('Alpha'), findsOneWidget);
    await tester.pump(const Duration(milliseconds: 600));
    expect((await r.songs.load()).map((s) => s.id), ['a', 'b']);
    expect((await r.lists.load()).single.songIds, ['a', 'b']);
  });

  testWidgets('a conflict is put to the user, and Keep both is the default', (tester) async {
    final r = await pump(tester, songs: [a.copyWith(name: 'Alpha (mine)')], lists: const []);
    r.transport.toPick = PickedFile(name: 'x.metro', bytes: fileOf(const ShareBundle(songs: [a])));
    await menu(tester, 'Import from file…');
    expect(find.byKey(const Key('conflict-choice')), findsOneWidget);
    expect(find.textContaining('1 item exists here but differs'), findsOneWidget);
    expect(find.textContaining('(imported)'), findsOneWidget, reason: 'the default is explained');
    await tester.tap(find.byKey(const Key('import-confirm')));
    await tester.pumpAndSettle();
    expect(find.textContaining('Kept both versions'), findsOneWidget);
    expect(find.text('Alpha (mine)'), findsOneWidget);
    expect(find.text('Alpha (imported)'), findsOneWidget);
  });

  testWidgets('Replace and Skip are chosen from the same dialog', (tester) async {
    for (final (label, expected) in [('Replace', 'Alpha'), ('Skip', 'Alpha (mine)')]) {
      final r = await pump(tester, songs: [a.copyWith(name: 'Alpha (mine)')], lists: const []);
      r.transport.toPick = PickedFile(name: 'x.metro', bytes: fileOf(const ShareBundle(songs: [a])));
      await menu(tester, 'Import from file…');
      await tester.tap(find.text(label));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('import-confirm')));
      await tester.pumpAndSettle();
      expect(find.text(expected), findsOneWidget, reason: label);
      expect(find.text('Alpha (imported)'), findsNothing);
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('cancelling the import dialog changes nothing', (tester) async {
    final r = await pump(tester, songs: const [], lists: const []);
    r.transport.toPick = PickedFile(name: 'x.metro', bytes: fileOf(const ShareBundle(songs: [a])));
    await menu(tester, 'Import from file…');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(find.text('Alpha'), findsNothing);
    expect(await r.songs.load(), isEmpty);
  });

  testWidgets('importing a file that is already fully here says so', (tester) async {
    final r = await pump(tester);
    r.transport.toPick = PickedFile(name: 'x.metro', bytes: fileOf(const ShareBundle(songs: [a, b], playlists: [gig])));
    await menu(tester, 'Import from file…');
    expect(find.byKey(const Key('import-dialog')), findsNothing);
    expect(find.textContaining('already here'), findsOneWidget);
  });

  testWidgets('a file that is not ours, or no file, gives a clear answer', (tester) async {
    final r = await pump(tester);
    r.transport.toPick = PickedFile(name: 'photo.jpg', bytes: Uint8List.fromList(utf8.encode('not json')));
    await menu(tester, 'Import from file…');
    expect(find.text("That doesn't look like a Metronomex file."), findsOneWidget);
    r.transport.toPick = null; // backed out of the picker
    await menu(tester, 'Import from file…');
    expect(find.byKey(const Key('import-dialog')), findsNothing);
  });

  testWidgets('wide layout: the same menu is in the list header', (tester) async {
    final r = await pump(tester, size: const Size(1200, 900));
    await menu(tester, 'Share everything…');
    expect(r.transport.sent.length, 1);
  });

  testWidgets('no overflow on a small phone with the menu and the import dialog', (tester) async {
    final r = await pump(tester, size: const Size(360, 640), songs: [a.copyWith(name: 'Alpha (mine)')], lists: const []);
    r.transport.toPick = PickedFile(
        name: 'a-rather-long-file-name-from-a-chat-app (3).metro', bytes: fileOf(const ShareBundle(songs: [a, b], playlists: [gig])));
    await menu(tester, 'Import from file…');
    expect(tester.takeException(), isNull);
  });
}
