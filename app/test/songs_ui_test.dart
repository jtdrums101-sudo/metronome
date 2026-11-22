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

Future<Harness> pump(WidgetTester tester,
    {List<Song> songs = const [], Size size = const Size(900, 2000)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  final repo = MemorySongRepository(songs);
  await tester.pumpWidget(MetronomeApp(engine: engine, library: testLibrary, songRepository: repo));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Songs'));
  await tester.pumpAndSettle();
  return Harness(tester, engine, repo);
}

const two = Song(id: 's1', name: 'Two parts', sections: [
  SongSection(name: 'Verse', bars: 8, bpmStart: 100),
  SongSection(name: 'Chorus', bars: 4, bpmStart: 120, countInBars: 1),
]);

void main() {
  testWidgets('empty state leads to a new song with an Intro section', (tester) async {
    final h = await pump(tester);
    expect(find.text('No songs yet'), findsOneWidget);
    await tester.tap(find.byKey(const Key('create-first-song')));
    await tester.pumpAndSettle();
    expect(find.text('Edit song'), findsOneWidget);
    expect(find.text('Add section'), findsOneWidget);
    final songs = await h.saved();
    expect(songs.single.sections.single.name, 'Intro');
    expect(songs.single.sections.single.countInBars, 1);
  });

  testWidgets('renaming, adding a section and editing bars are saved', (tester) async {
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
    expect(song.sections[2].bars, 4, reason: 'a new section copies the previous one');
    expect(song.sections[2].countInBars, 0, reason: 'but without a count-in');

    final plus = find.byKey(const Key('bars-plus-0'));
    await tester.ensureVisible(plus);
    await tester.tap(plus);
    await tester.pump();
    song = (await h.saved()).single;
    expect(song.sections[0].bars, 9);
  });

  testWidgets('gradual tempo change and meter with accent grouping', (tester) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();

    final ramp = find.byKey(const Key('ramp-1'));
    await tester.ensureVisible(ramp);
    await tester.tap(ramp);
    await tester.pumpAndSettle();
    var s = (await h.saved()).single.sections[1];
    expect(s.isRamp, isTrue);
    expect(s.bpmEnd, 140);
    expect(find.text('Tempo from'), findsOneWidget);
    await tester.tap(ramp); // off again
    await tester.pumpAndSettle();
    s = (await h.saved()).single.sections[1];
    expect(s.isRamp, isFalse);

    // 7/8 gets 2+2+3
    final den = find.byKey(const Key('den-1'));
    await tester.ensureVisible(den);
    await tester.tap(den);
    await tester.pumpAndSettle();
    await tester.tap(find.text('8').last);
    await tester.pumpAndSettle();
    final num = find.byKey(const Key('num-1'));
    await tester.tap(num);
    await tester.pumpAndSettle();
    await tester.tap(find.text('7').last);
    await tester.pumpAndSettle();
    s = (await h.saved()).single.sections[1];
    expect((s.num, s.den), (7, 8));
    expect(s.groups, isEmpty, reason: 'straight by default');
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('group-straight-1'))).selected, isTrue);
    // grouping is an option
    await tester.tap(find.text('2 + 2 + 3'));
    await tester.pumpAndSettle();
    s = (await h.saved()).single.sections[1];
    expect(s.groups, [2, 2, 3]);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('group-straight-1'))).selected, isFalse);
    // and Straight takes it away again
    await tester.tap(find.byKey(const Key('group-straight-1')));
    await tester.pumpAndSettle();
    s = (await h.saved()).single.sections[1];
    expect(s.groups, isEmpty);
  });

  testWidgets('a section can be set to announce a word, and cleared again', (tester) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    final dd = find.byKey(const Key('cue-1'));
    await tester.ensureVisible(dd);
    await tester.tap(dd);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chorus').last);
    await tester.pumpAndSettle();
    expect((await h.saved()).single.sections[1].cue, CueWord.chorus);

    await tester.tap(find.byKey(const Key('cue-1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Nothing').last);
    await tester.pumpAndSettle();
    expect((await h.saved()).single.sections[1].cue, isNull);
  });

  testWidgets('count-in per section can be changed', (tester) async {
    final h = await pump(tester, songs: [two]);
    await tester.tap(find.text('Two parts'));
    await tester.pumpAndSettle();
    final chip = find.byKey(const Key('countin-0-2'));
    await tester.ensureVisible(chip);
    await tester.tap(chip);
    await tester.pump();
    expect((await h.saved()).single.sections[0].countInBars, 2);
  });

  testWidgets('sections can be reordered by dragging the handle', (tester) async {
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

  testWidgets('playing a song from the editor sends all sections and shows progress',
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
  });

  testWidgets('each song in the list shows its coloured section strip with real size', (tester) async {
    await pump(tester, songs: [two]);
    for (var i = 0; i < 2; i++) {
      final r = tester.getRect(find.byKey(Key('strip-$i')));
      expect(r.width, greaterThan(10), reason: 'segment $i is visible');
      expect(r.height, 8, reason: 'segment $i has the strip height');
    }
    // Chorus (4 bars) is half as wide as Verse (8 bars)
    expect(tester.getSize(find.byKey(const Key('strip-0'))).width /
        tester.getSize(find.byKey(const Key('strip-1'))).width, closeTo(2, 0.1));
  });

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

  testWidgets('delete asks first, then removes the song from the list', (tester) async {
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

  testWidgets('deleting from inside the editor returns to the list', (tester) async {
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

  testWidgets('the song editor fits a small phone (360x640), all the way down', (tester) async {
    await pump(tester, size: const Size(360, 640), songs: [
      const Song(id: 'p', name: 'Phone', sections: [
        SongSection(name: 'A very long section name to test wrapping', bars: 128, bpmStart: 90, bpmEnd: 150, num: 7, den: 8, groups: [2, 2, 3], subdiv: 3, countInBars: 2),
        SongSection(bars: 4),
      ]),
    ]);
    expect(tester.takeException(), isNull, reason: 'song list');
    await tester.tap(find.text('Phone'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'editor top');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -6000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'editor bottom');
  });
}
