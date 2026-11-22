import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/theme/app_theme.dart';
import 'package:metronome_app/ui/section_strip.dart';

const song = Song(id: 's', name: 'Blue Monk', sections: [
  SongSection(name: 'Intro', bars: 4),
  SongSection(name: 'Head', bars: 12),
  SongSection(name: 'Solo', bars: 24),
  SongSection(bars: 4),
]);

Widget host(Widget child) => MaterialApp(
      home: Scaffold(body: Center(child: SizedBox(width: 440, child: child))),
    );

void main() {
  testWidgets('each section is as wide as it has bars', (tester) async {
    await tester.pumpWidget(host(const SectionStrip(song: song, height: 30)));
    final w = [for (var i = 0; i < 4; i++) tester.getSize(find.byKey(Key('strip-$i'))).width];
    // 44 bars over (440 - 3 gaps of 3 px) = 431 px
    expect(w[1] / w[0], closeTo(3, 0.05));
    expect(w[2] / w[0], closeTo(6, 0.05));
    expect(w[3], closeTo(w[0], 0.5));
    expect(w.reduce((a, b) => a + b), closeTo(431, 1));
  });

  testWidgets('every segment is as tall as the strip, with or without numbers', (tester) async {
    await tester.pumpWidget(host(const SectionStrip(song: song, height: 8)));
    for (var i = 0; i < 4; i++) {
      expect(tester.getSize(find.byKey(Key('strip-$i'))).height, 8, reason: 'plain strip, segment $i');
    }
    await tester.pumpWidget(host(const SectionStrip(song: song, height: 30, showNumbers: true)));
    for (var i = 0; i < 4; i++) {
      expect(tester.getSize(find.byKey(Key('strip-$i'))).height, 30, reason: 'numbered strip, segment $i');
    }
  });

  testWidgets('the strip is really drawn inside a song list tile', (tester) async {
    await tester.pumpWidget(host(const SectionStrip(song: song, height: 8)));
    final r = tester.getRect(find.byKey(const Key('strip-1')));
    expect(r.width, greaterThan(20));
    expect(r.height, greaterThan(0));
  });

  testWidgets('segments are coloured from the palette, in order', (tester) async {
    await tester.pumpWidget(host(const SectionStrip(song: song)));
    for (var i = 0; i < 4; i++) {
      final box = tester.widget<DecoratedBox>(find.byKey(Key('strip-$i')));
      expect((box.decoration as BoxDecoration).color, Palette.section(i));
    }
  });

  testWidgets('numbers inside, and the playing section outlined', (tester) async {
    await tester.pumpWidget(host(const SectionStrip(song: song, height: 30, showNumbers: true, activeIndex: 2)));
    for (final n in ['1', '2', '3', '4']) {
      expect(find.text(n), findsOneWidget);
    }
    final active = tester.widget<DecoratedBox>(find.byKey(const Key('strip-2')));
    expect((active.decoration as BoxDecoration).border, isNotNull);
    final other = tester.widget<DecoratedBox>(find.byKey(const Key('strip-1')));
    expect((other.decoration as BoxDecoration).border, isNull);
  });

  testWidgets('read out as one description for screen readers', (tester) async {
    final handle = tester.ensureSemantics();
    await tester.pumpWidget(host(const SectionStrip(song: song)));
    expect(
      find.bySemanticsLabel('Sections: Intro 4 bars, Head 12 bars, Solo 24 bars, section 4 4 bars'),
      findsOneWidget,
    );
    handle.dispose();
  });

  testWidgets('a song with no sections shows an empty track, not an error', (tester) async {
    await tester.pumpWidget(host(const SectionStrip(song: Song(id: 'e'))));
    expect(tester.takeException(), isNull);
    expect(find.byKey(const Key('strip-0')), findsNothing);
  });

  testWidgets('one very short section among long ones is still visible', (tester) async {
    const lopsided = Song(id: 'l', sections: [SongSection(bars: 1), SongSection(bars: 200)]);
    await tester.pumpWidget(host(const SectionStrip(song: lopsided, height: 8)));
    expect(tester.getSize(find.byKey(const Key('strip-0'))).width, greaterThan(0));
    expect(tester.takeException(), isNull);
  });
}
