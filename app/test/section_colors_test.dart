import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/theme/app_theme.dart';
import 'package:metronome_app/ui/section_strip.dart';

import 'controller_test.dart' show testLibrary;

List<SongSection> named(List<String> names) => [for (final n in names) SongSection(name: n)];

const verseChorus = Song(id: 's', name: 'Pop', sections: [
  SongSection(name: 'Verse', bars: 4),
  SongSection(name: 'Chorus', bars: 4),
  SongSection(name: 'verse ', bars: 4), // same name, different case and spacing
  SongSection(name: 'Chorus', bars: 4),
  SongSection(name: 'Bridge', bars: 2),
]);

void main() {
  group('sectionColorIndexes', () {
    test('same names share a colour; new names take the next one in order', () {
      expect(sectionColorIndexes(named(['Verse', 'Chorus', 'Verse', 'Chorus', 'Bridge'])),
          [0, 1, 0, 1, 2]);
    });

    test('names match regardless of case and surrounding spaces', () {
      expect(sectionColorIndexes(named(['Verse', ' verse', 'VERSE '])), [0, 0, 0]);
    });

    test('unnamed sections each keep a colour of their own', () {
      expect(sectionColorIndexes(named(['', '', 'Verse', ''])), [0, 1, 2, 3]);
    });

    test('a song without repeats looks as before: one colour per position', () {
      expect(sectionColorIndexes(named(['Intro', 'Verse', 'Outro'])), [0, 1, 2]);
    });

    test('empty song', () => expect(sectionColorIndexes(const []), isEmpty));
  });

  testWidgets('the strip colours repeated sections alike', (tester) async {
    await tester.pumpWidget(const MaterialApp(
      home: Scaffold(body: SectionStrip(song: verseChorus, height: 30)),
    ));
    Color colorOf(int i) {
      final box = tester.widget<DecoratedBox>(find.byKey(Key('strip-$i')));
      return (box.decoration as BoxDecoration).color!;
    }

    expect(colorOf(0), colorOf(2));
    expect(colorOf(1), colorOf(3));
    expect(colorOf(0), isNot(colorOf(1)));
    expect(colorOf(4), Palette.section(2));
  });

  testWidgets('the editor rows use the same colours', (tester) async {
    tester.view.physicalSize = const Size(800, 2400);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(MetronomeApp(
      engine: FakeEngine(),
      library: testLibrary,
      songRepository: MemorySongRepository([verseChorus]),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Pop').first);
    await tester.pumpAndSettle();
    Color avatar(int i) => tester
        .widget<CircleAvatar>(find.descendant(
            of: find.byKey(Key('section-row-$i')), matching: find.byType(CircleAvatar)))
        .backgroundColor!;
    expect(avatar(0), avatar(2));
    expect(avatar(1), avatar(3));
    expect(avatar(0), isNot(avatar(1)));
    expect(avatar(0), Palette.section(0));
  });
}
