import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

class Harness {
  Harness(this.tester, this.engine, this.repo);
  final WidgetTester tester;
  final FakeEngine engine;
  final MemorySongRepository repo;

  Future<List<Song>> saved() async {
    await tester.pump();
    await tester.pump();
    return repo.load();
  }
}

Future<Harness> pump(
  WidgetTester tester, {
  List<Song> songs = const [],
  Size size = const Size(800, 2000),
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  final repo = MemorySongRepository(songs);
  await tester.pumpWidget(
    MetronomeApp(engine: engine, library: testLibrary, songRepository: repo),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Songs'));
  await tester.pumpAndSettle();
  return Harness(tester, engine, repo);
}

const two = Song(
  id: 's1',
  name: 'Two parts',
  sections: [
    SongSection(name: 'Verse', bars: 8, bpmStart: 100),
    SongSection(name: 'Chorus', bars: 4, bpmStart: 120, countInBars: 1),
  ],
);

void main() {
  testWidgets('empty state leads to a new song with an Intro section', (
    tester,
  ) async {
    final h = await pump(tester);
    expect(find.text('No songs yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('create-first-song')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('new-blank')));
    await tester.pumpAndSettle();
    expect(find.text('Edit song'), findsOneWidget);
    expect(find.text('Add section'), findsOneWidget);
    final songs = await h.saved();
    expect(songs.single.sections.single.name, 'Intro');
    expect(songs.single.sections.single.countInBars, 1);
  });

  Future<void> openRow(WidgetTester tester, int i) async {
    final row = find.byKey(Key('section-row-$i'));
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pumpAndSettle();
  }

  Future<void> pickChoice(
    WidgetTester tester,
    String openKey,
    int i,
    String label,
  ) async {
    final f = find.byKey(Key('$openKey-$i'));
    await tester.ensureVisible(f);
    await tester.tap(f);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('choice-$label')));
    await tester.pumpAndSettle();
  }

  testWidgets(
    'rename, add a section and edit its bars (wide window: the row opens inline)',
    (tester) async {
      final h = await pump(tester, songs: [two]);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('song-name')), 'My tune');
      await tester.ensureVisible(find.byKey(const Key('add-section')));
      await tester.tap(find.byKey(const Key('add-section')));
      await tester.pumpAndSettle();
      var song = (await h.saved()).single;
      expect(song.name, 'My tune');
      expect(song.sections.length, 3);
      expect(
        song.sections[2].bars,
        4,
        reason: 'a new section copies the previous one',
      );
      expect(song.sections[2].countInBars, 0, reason: 'but without a count-in');

      await openRow(tester, 0);
      final plus = find.byKey(const Key('bars-plus-0'));
      await tester.tap(plus);
      await tester.pump();
      song = (await h.saved()).single;
      expect(song.sections[0].bars, 9);
      await tester.tap(find.byKey(const Key('bars-minus-0')));
      await tester.pump();
      expect((await h.saved()).single.sections[0].bars, 8);
    },
  );

  testWidgets('rows read as a one-line summary of the section', (tester) async {
    await pump(
      tester,
      songs: [
        const Song(
          id: 'q',
          name: 'Summaries',
          sections: [
            SongSection(name: 'Verse', bars: 8, bpmStart: 100),
            SongSection(
              name: 'Chorus',
              bars: 4,
              bpmStart: 120,
              countInBars: 1,
              cue: CueWord.chorus,
            ),
            SongSection(
              bars: 16,
              bpmStart: 90,
              bpmEnd: 140,
              num: 7,
              den: 8,
              groups: [2, 2, 3],
            ),
          ],
        ),
      ],
    );
    await tester.tap(find.text('Summaries'));
    await tester.pumpAndSettle();
    expect(find.text('8 bars · 100 BPM · 4/4'), findsOneWidget);
    expect(
      find.byKey(const Key('section-extras-0')),
      findsNothing,
      reason: 'nothing extra to say',
    );
    expect(find.text('4 bars · 120 BPM · 4/4'), findsOneWidget);
    expect(
      find.text('Count-in 1 · Says Chorus'),
      findsOneWidget,
      reason: 'extras get their own line',
    );
    expect(
      find.text('Section 3'),
      findsOneWidget,
      reason: 'unnamed sections get a number',
    );
    expect(
      find.text('16 bars · 90 to 140 BPM · 7/8 · 2 + 2 + 3'),
      findsOneWidget,
    );
  });

  testWidgets('only one section is open at a time on a wide window', (
    tester,
  ) async {
    await pump(tester, songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('bars-plus-0')),
      findsNothing,
      reason: 'closed by default',
    );
    await openRow(tester, 0);
    expect(find.byKey(const Key('bars-plus-0')), findsOneWidget);
    await openRow(tester, 1);
    expect(find.byKey(const Key('bars-plus-1')), findsOneWidget);
    expect(find.byKey(const Key('bars-plus-0')), findsNothing);
    await openRow(tester, 1);
    expect(
      find.byKey(const Key('bars-plus-1')),
      findsNothing,
      reason: 'tap again to close',
    );
  });

  testWidgets(
    'gradual tempo change shows its end tempo only while switched on',
    (tester) async {
      final h = await pump(tester, songs: [two]);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await openRow(tester, 1);
      expect(
        find.byKey(const Key('end-plus-1')),
        findsNothing,
        reason: 'no end tempo while steady',
      );
      expect(find.text('Ends at'), findsNothing);

      final ramp = find.byKey(const Key('ramp-1'));
      await tester.ensureVisible(ramp);
      await tester.tap(ramp);
      await tester.pumpAndSettle();
      var s = (await h.saved()).single.sections[1];
      expect(s.isRamp, isTrue);
      expect(s.bpmEnd, 140);
      expect(find.text('Ends at'), findsOneWidget);
      expect(find.text('Tempo at the start'), findsOneWidget);
      await tester.tap(find.byKey(const Key('end-plus-1')));
      await tester.pump();
      expect((await h.saved()).single.sections[1].bpmEnd, 141);

      await tester.tap(ramp); // off again
      await tester.pumpAndSettle();
      s = (await h.saved()).single.sections[1];
      expect(s.isRamp, isFalse);
      expect(find.byKey(const Key('end-plus-1')), findsNothing);
    },
  );

  testWidgets(
    'meter: 7/8 starts straight; a grouping or Straight can be chosen',
    (tester) async {
      final h = await pump(tester, songs: [two]);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await openRow(tester, 1);
      final meter = find.byKey(const Key('meter-1'));
      await tester.ensureVisible(meter);
      await tester.tap(meter);
      await tester.pumpAndSettle();
      expect(find.text('Time signature'), findsOneWidget);
      await tester.tap(find.widgetWithText(ChoiceChip, '7/8'));
      await tester.pumpAndSettle();
      var s = (await h.saved()).single.sections[1];
      expect((s.num, s.den), (7, 8));
      expect(s.groups, isEmpty, reason: 'straight by default');
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const Key('group-straight')))
            .selected,
        isTrue,
      );
      await tester.tap(find.text('2 + 2 + 3'));
      await tester.pumpAndSettle();
      expect((await h.saved()).single.sections[1].groups, [2, 2, 3]);
      await tester.tap(find.byKey(const Key('group-straight')));
      await tester.pumpAndSettle();
      expect((await h.saved()).single.sections[1].groups, isEmpty);
      await tester.tap(find.byKey(const Key('sheet-done')));
      await tester.pumpAndSettle();
      expect(find.text('4 bars · 120 BPM · 7/8'), findsOneWidget);
      expect(find.text('Count-in 1'), findsOneWidget);
    },
  );

  testWidgets(
    'subdivision, count-in and the announced word are chosen from lists',
    (tester) async {
      final h = await pump(tester, songs: [two]);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      await openRow(tester, 1);

      await pickChoice(tester, 'subdiv', 1, '3 per beat');
      expect((await h.saved()).single.sections[1].subdiv, 3);
      await pickChoice(tester, 'countin', 1, '2 bars');
      expect((await h.saved()).single.sections[1].countInBars, 2);
      await pickChoice(tester, 'cue', 1, 'Chorus');
      expect((await h.saved()).single.sections[1].cue, CueWord.chorus);
      expect(find.text('Chorus'), findsWidgets);
      await pickChoice(tester, 'cue', 1, 'Nothing');
      expect((await h.saved()).single.sections[1].cue, isNull);
      // the choice that is current is marked
      await tester.tap(find.byKey(const Key('countin-1')));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ListTile>(find.byKey(const Key('choice-2 bars')))
            .selected,
        isTrue,
      );
      await tester.tap(find.byKey(const Key('choice-None')));
      await tester.pumpAndSettle();
      expect((await h.saved()).single.sections[1].countInBars, 0);
    },
  );

  testWidgets('phone: tapping a section opens a sheet with large controls', (
    tester,
  ) async {
    final h = await pump(tester, size: const Size(390, 844), songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    expect(
      find.byKey(const Key('bars-plus-0')),
      findsNothing,
      reason: 'nothing inline on a phone',
    );

    await openRow(tester, 1);
    expect(find.text('Section 2'), findsWidgets);
    expect(find.byKey(const Key('section-name')), findsOneWidget);
    for (final label in [
      'Bars',
      'Tempo',
      'Gradual tempo change',
      'Meter',
      'Subdivision',
      'Count-in',
      'Voice announces',
    ]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    await tester.tap(find.byKey(const Key('bars-plus-1')));
    await tester.pump();
    expect((await h.saved()).single.sections[1].bars, 5);
    await tester.enterText(find.byKey(const Key('section-name')), 'Hook');
    await tester.pump();
    expect((await h.saved()).single.sections[1].name, 'Hook');

    // nested sheets sit on top, and the form behind them stays in step
    await pickChoice(tester, 'countin', 1, '4 bars');
    expect(find.text('4 bars'), findsWidgets);
    await tester.tap(find.byKey(const Key('sheet-done')));
    await tester.pumpAndSettle();
    expect(find.text('Hook'), findsOneWidget);
    expect(find.text('5 bars · 120 BPM · 4/4'), findsOneWidget);
    expect(find.text('Count-in 4'), findsOneWidget);
  });

  testWidgets('phone: the sheet can delete its section, after asking', (
    tester,
  ) async {
    final h = await pump(tester, size: const Size(390, 844), songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    await openRow(tester, 1);
    await tester.tap(find.byKey(const Key('sheet-delete-section')));
    await tester.pumpAndSettle();
    expect(find.text('Delete section?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await h.saved()).single.sections.length, 2);

    await openRow(tester, 1);
    await tester.tap(find.byKey(const Key('sheet-delete-section')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect((await h.saved()).single.sections.map((e) => e.name), ['Verse']);
  });

  testWidgets('deleting from the row menu asks first', (tester) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Section options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete section'));
    await tester.pumpAndSettle();
    expect(find.text('Delete section?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await h.saved()).single.sections.length, 2);
    await tester.tap(find.byTooltip('Section options').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete section'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect((await h.saved()).single.sections.map((e) => e.name), ['Chorus']);
  });

  testWidgets('sections can be reordered by dragging the handle', (
    tester,
  ) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    final handle = find.byIcon(Icons.drag_indicator).first;
    final g = await tester.startGesture(tester.getCenter(handle));
    await tester.pump(const Duration(milliseconds: 100));
    for (var i = 0; i < 12; i++) {
      await g.moveBy(const Offset(0, 60));
      await tester.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    await tester.pumpAndSettle();
    final names = (await h.saved()).single.sections.map((s) => s.name).toList();
    expect(names, ['Chorus', 'Verse']);
  });

  testWidgets(
    'playing a song from the editor sends all sections and shows progress',
    (tester) async {
      final h = await pump(tester, songs: [two]);
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('song-play')));
      await tester.pump();
      expect(h.engine.running, isTrue);
      expect(h.engine.song.length, 2);
      expect(find.text('Stop'), findsOneWidget);

      h.engine.pos = const Position(section: 1, bar: 2, beat: 3);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Section 2/2 · bar 3/4 · beat 4'), findsOneWidget);

      h.engine.pos = const Position(section: 1, bar: 0, beat: 1, countIn: true);
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.text('Count-in · bar 1/1'), findsOneWidget);

      await tester.tap(find.byKey(const Key('song-play')));
      await tester.pump();
      expect(h.engine.running, isFalse);
      expect(find.text('Play song'), findsOneWidget);
    },
  );

  testWidgets(
    'each song in the list shows its coloured section strip with real size',
    (tester) async {
      await pump(tester, songs: [two]);
      for (var i = 0; i < 2; i++) {
        final r = tester.getRect(find.byKey(Key('strip-$i')));
        expect(r.width, greaterThan(10), reason: 'segment $i is visible');
        expect(r.height, 8, reason: 'segment $i has the strip height');
      }
      // Chorus (4 bars) is half as wide as Verse (8 bars)
      expect(
        tester.getSize(find.byKey(const Key('strip-0'))).width /
            tester.getSize(find.byKey(const Key('strip-1'))).width,
        closeTo(2, 0.1),
      );
    },
  );

  testWidgets('a song can be played straight from the list', (tester) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.byKey(const Key('play-s1')));
    await tester.pump();
    expect(h.engine.running, isTrue);
    expect(h.engine.song.length, 2);
    await tester.tap(find.byKey(const Key('play-s1')));
    await tester.pump();
    expect(h.engine.running, isFalse);
  });

  testWidgets('delete asks first, then removes the song from the list', (
    tester,
  ) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Delete song?'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect((await h.saved()), hasLength(1));

    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('No songs yet'), findsOneWidget);
    expect(await h.saved(), isEmpty);
  });

  testWidgets('deleting from inside the editor returns to the list', (
    tester,
  ) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('delete-song')));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Delete'));
    await tester.pumpAndSettle();
    expect(find.text('Edit song'), findsNothing);
    expect(find.text('No songs yet'), findsOneWidget);
    expect(await h.saved(), isEmpty);
  });

  testWidgets(
    'the song editor fits a small phone (360x640), all the way down',
    (tester) async {
      await pump(
        tester,
        size: const Size(360, 640),
        songs: [
          const Song(
            id: 'p',
            name: 'Phone',
            sections: [
              SongSection(
                name: 'A very long section name to test wrapping',
                bars: 128,
                bpmStart: 90,
                bpmEnd: 150,
                num: 7,
                den: 8,
                groups: [2, 2, 3],
                subdiv: 3,
                countInBars: 2,
              ),
              SongSection(bars: 4),
            ],
          ),
        ],
      );
      expect(tester.takeException(), isNull, reason: 'song list');
      await tester.tap(find.text('Phone'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'editor top');
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'editor bottom');
    },
  );
}
