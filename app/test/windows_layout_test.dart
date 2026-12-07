import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/export/export_destination.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

const two = Song(
  id: 's1',
  name: 'Two parts',
  sections: [
    SongSection(name: 'Verse', bars: 8, bpmStart: 100),
    SongSection(name: 'Chorus', bars: 4, bpmStart: 120, countInBars: 1),
  ],
);
const other = Song(
  id: 's2',
  name: 'Other tune',
  sections: [SongSection(name: 'Only', bars: 2)],
);

class Rig {
  Rig(this.engine, this.repo);
  final FakeEngine engine;
  final MemorySongRepository repo;
  Future<List<Song>> saved(WidgetTester t) async {
    await t.pump();
    await t.pump();
    return repo.load();
  }
}

Future<Rig> open(
  WidgetTester tester,
  Size size, {
  List<Song> songs = const [two, other],
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  final repo = MemorySongRepository(songs);
  await tester.pumpWidget(
    MetronomeApp(
      engine: engine,
      library: testLibrary,
      songRepository: repo,
      exportDestination: MemoryDestination(),
    ),
  );
  await tester.pumpAndSettle();
  return Rig(engine, repo);
}

void main() {
  group('navigation follows the window size', () {
    testWidgets('a wide window gets a side rail and no bottom bar', (
      tester,
    ) async {
      await open(tester, const Size(1100, 800));
      expect(find.byKey(const Key('nav-rail')), findsOneWidget);
      expect(find.byKey(const Key('nav-bar')), findsNothing);
      for (final tab in ['Metronome', 'Songs', 'Playlists', 'Settings']) {
        expect(
          find.text(tab),
          findsOneWidget,
          reason: '$tab is labelled in the rail',
        );
      }
      await tester.tap(find.text('Settings'));
      await tester.pumpAndSettle();
      expect(find.text('Click sounds'), findsOneWidget);
      await tester.tap(find.text('Metronome'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('bpm-value')), findsOneWidget);
    });

    testWidgets('a phone keeps the bottom bar', (tester) async {
      await open(tester, const Size(390, 844));
      expect(find.byKey(const Key('nav-bar')), findsOneWidget);
      expect(find.byKey(const Key('nav-rail')), findsNothing);
    });

    testWidgets('the switch happens at 900 pixels', (tester) async {
      await open(tester, const Size(899, 800));
      expect(find.byKey(const Key('nav-bar')), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      await open(tester, const Size(900, 800));
      expect(find.byKey(const Key('nav-rail')), findsOneWidget);
    });

    testWidgets('the Songs page switches at the same 900 pixels as the rail', (
      tester,
    ) async {
      await open(tester, const Size(899, 800));
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('no-selection')), findsNothing);
      expect(
        find.byKey(const Key('new-song')),
        findsOneWidget,
        reason: 'phone layout: floating button',
      );
      await tester.pumpWidget(
        const SizedBox(),
      ); // a fresh app for the second window size
      await open(tester, const Size(900, 800));
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('no-selection')), findsOneWidget);
    });

    testWidgets('no overflow in the rail layout on a short window', (
      tester,
    ) async {
      await open(tester, const Size(1000, 480));
      for (final tab in ['Songs', 'Playlists', 'Settings', 'Metronome']) {
        await tester.tap(find.text(tab));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
      }
    });
  });

  group('Songs: list and editor side by side', () {
    Future<Rig> songsTab(
      WidgetTester tester, {
      List<Song> songs = const [two, other],
    }) async {
      final r = await open(tester, const Size(1200, 800), songs: songs);
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();
      return r;
    }

    testWidgets('nothing is selected at first, and the list is on the left', (
      tester,
    ) async {
      await songsTab(tester);
      expect(find.byKey(const Key('no-selection')), findsOneWidget);
      expect(find.text('Two parts'), findsOneWidget);
      expect(find.text('Other tune'), findsOneWidget);
      expect(find.byKey(const Key('song-name')), findsNothing);
    });

    testWidgets(
      'tapping a song shows its editor beside the list, without leaving the page',
      (tester) async {
        await songsTab(tester);
        await tester.tap(find.text('Two parts'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('no-selection')), findsNothing);
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('song-name')))
              .controller!
              .text,
          'Two parts',
        );
        expect(
          find.text('Edit song'),
          findsNothing,
          reason: 'no separate page, no app bar',
        );
        expect(find.byType(BackButton), findsNothing);
        // the list is still there, to the left of the editor
        final list = tester.getRect(find.text('Other tune'));
        final editor = tester.getRect(find.byKey(const Key('song-name')));
        expect(list.right, lessThan(editor.left));
        expect(find.byKey(const Key('section-row-0')), findsOneWidget);
      },
    );

    testWidgets('selecting another song swaps the editor', (tester) async {
      await songsTab(tester);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Other tune'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('song-name')))
            .controller!
            .text,
        'Other tune',
      );
      expect(
        find.byKey(const Key('section-row-1')),
        findsNothing,
        reason: 'the other song has one section',
      );
    });

    testWidgets('editing happens right there and is saved', (tester) async {
      final r = await songsTab(tester);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('song-name')), 'Renamed');
      await tester.pump();
      await tester.tap(find.byKey(const Key('section-row-0')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bars-plus-0')));
      await tester.pump();
      final saved = (await r.saved(tester)).first;
      expect(saved.name, 'Renamed');
      expect(saved.sections[0].bars, 9);
      expect(
        find.text('Renamed'),
        findsWidgets,
        reason: 'the list tile follows the name',
      );
    });

    testWidgets('New creates a song and selects it', (tester) async {
      final r = await songsTab(tester);
      await tester.tap(find.byKey(const Key('new-song')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-blank')));
      await tester.pumpAndSettle();
      expect((await r.saved(tester)).length, 3);
      expect(find.byKey(const Key('song-name')), findsOneWidget);
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('song-name')))
            .controller!
            .text,
        'New song',
      );
    });

    testWidgets('deleting the open song from the editor clears the pane', (
      tester,
    ) async {
      final r = await songsTab(tester);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('delete-song')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('no-selection')), findsOneWidget);
      expect((await r.saved(tester)).map((s) => s.name), ['Other tune']);
    });

    testWidgets(
      'deleting from the list menu also clears the pane if it was open',
      (tester) async {
        final r = await songsTab(tester);
        await tester.tap(find.text('Two parts'));
        await tester.pumpAndSettle();
        await tester.tap(find.byTooltip('More').first);
        await tester.pumpAndSettle();
        await tester.tap(find.text('Delete'));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('no-selection')), findsOneWidget);
        expect((await r.saved(tester)).length, 1);
      },
    );

    testWidgets('play from a list tile, and play song from the editor bar', (
      tester,
    ) async {
      final r = await songsTab(tester);
      await tester.tap(find.byKey(const Key('play-s2')));
      await tester.pump();
      expect(r.engine.running, isTrue);
      expect(r.engine.song.length, 1);
      await tester.tap(find.byKey(const Key('play-s2')));
      await tester.pump();
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('song-play')));
      await tester.pump();
      expect(r.engine.song.length, 2);
      await tester.tap(find.byKey(const Key('song-play')));
      await tester.pump();
    });

    testWidgets('export opens from the embedded editor', (tester) async {
      await songsTab(tester);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('export-song')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('export-button')), findsOneWidget);
    });

    testWidgets('an empty library invites you to create the first song', (
      tester,
    ) async {
      await songsTab(tester, songs: const []);
      expect(
        find.text('No songs yet. Create one to get started.'),
        findsOneWidget,
      );
      expect(find.byKey(const Key('no-selection')), findsOneWidget);
    });

    testWidgets('a section can be reordered in the embedded editor', (
      tester,
    ) async {
      final r = await songsTab(tester);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      final handle = find.byIcon(Icons.drag_indicator).first;
      final g = await tester.startGesture(tester.getCenter(handle));
      await tester.pump(const Duration(milliseconds: 100));
      for (var i = 0; i < 8; i++) {
        await g.moveBy(const Offset(0, 40));
        await tester.pump(const Duration(milliseconds: 30));
      }
      await g.up();
      await tester.pumpAndSettle();
      expect(
        (await r.saved(tester)).first.sections.map((s) => s.name).toList(),
        ['Chorus', 'Verse'],
      );
    });

    testWidgets(
      'narrower than the breakpoint it falls back to push navigation',
      (tester) async {
        await open(tester, const Size(850, 800));
        await tester.tap(find.text('Songs'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Two parts'));
        await tester.pumpAndSettle();
        expect(
          find.text('Edit song'),
          findsOneWidget,
          reason: 'a separate page with an app bar',
        );
      },
    );
  });
}
