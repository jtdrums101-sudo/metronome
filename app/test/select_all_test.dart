import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

final _song = Song(id: 's', name: 'Long one', sections: [
  for (var i = 0; i < 3; i++) SongSection(name: 'Part $i', bars: 8, bpmStart: 100.0 + i),
]);

Future<void> _open(WidgetTester tester, {Size size = const Size(400, 800)}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MetronomeApp(
    engine: FakeEngine(),
    library: testLibrary,
    songRepository: MemorySongRepository([_song]),
  ));
  await tester.pumpAndSettle();
}

TextSelection selectionOf(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText))).controller.selection;

String textOf(WidgetTester tester, Finder field) =>
    tester.widget<EditableText>(find.descendant(of: field, matching: find.byType(EditableText))).controller.text;

void main() {
  testWidgets('the tempo box opens with its number selected, so typing replaces it', (tester) async {
    await _open(tester);
    await tester.tap(find.byKey(const Key('dial-bpm')));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final text = textOf(tester, field);
    expect(text, isNotEmpty);
    expect(selectionOf(tester, field), TextSelection(baseOffset: 0, extentOffset: text.length));
  });

  testWidgets('the same on the wide (Windows) tempo box', (tester) async {
    await _open(tester, size: const Size(1500, 900));
    await tester.tap(find.byKey(const Key('bpm-value')));
    await tester.pumpAndSettle();
    final field = find.byType(TextField);
    final text = textOf(tester, field);
    expect(selectionOf(tester, field), TextSelection(baseOffset: 0, extentOffset: text.length));
  });

  testWidgets('tapping a name field selects the whole name; a second tap places the caret', (tester) async {
    await _open(tester);
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Long one').first);
    await tester.pumpAndSettle();
    final name = find.byKey(const Key('song-name'));
    await tester.tap(name);
    await tester.pumpAndSettle();
    expect(textOf(tester, name), 'Long one');
    expect(selectionOf(tester, name), const TextSelection(baseOffset: 0, extentOffset: 8));

    await tester.tap(name); // already focused: an ordinary tap, so the caret goes where tapped
    await tester.pumpAndSettle();
    expect(selectionOf(tester, name).isCollapsed, isTrue);
  });

  testWidgets('a section name field also selects its text on focus (desktop-wide editor)', (tester) async {
    await _open(tester, size: const Size(1500, 900));
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Long one').first);
    await tester.pumpAndSettle();
    final sec = find.byKey(const Key('section-name-0'));
    expect(sec, findsOneWidget);
    await tester.tap(sec);
    await tester.pumpAndSettle();
    expect(textOf(tester, sec), 'Part 0');
    expect(selectionOf(tester, sec), const TextSelection(baseOffset: 0, extentOffset: 6));
  });
}
