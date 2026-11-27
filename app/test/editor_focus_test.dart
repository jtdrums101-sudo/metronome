import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

final song = Song(id: 's', name: 'Long one', sections: [
  for (var i = 0; i < 9; i++) SongSection(name: 'Part $i', bars: 8, bpmStart: 100.0 + i),
]);

late MemorySongRepository repo;

Future<void> open(WidgetTester tester) async {
  tester.view.physicalSize = const Size(400, 800);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MetronomeApp(
    engine: FakeEngine(),
    library: testLibrary,
    songRepository: repo = MemorySongRepository([song]),
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Songs'));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Long one').first);
  await tester.pumpAndSettle();
}

double scrollOffset(WidgetTester tester) =>
    tester.state<ScrollableState>(find.byType(Scrollable).hitTestable().first).position.pixels;

void main() {
  testWidgets('copying a section after touching the song name does not open the keyboard or jump', (tester) async {
    await open(tester);
    // the player taps the song name (maybe to read it, or rename), then goes on to the sections
    await tester.tap(find.byKey(const Key('song-name')));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue, reason: 'the keyboard is up while editing the name');

    await tester.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -500));
    await tester.pumpAndSettle();
    final before = scrollOffset(tester);
    expect(before, greaterThan(100));

    await tester.tap(find.byTooltip('Section options').at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duplicate section'));
    await tester.pumpAndSettle();

    expect(tester.testTextInput.isVisible, isFalse, reason: 'the keyboard must stay closed');
    expect(scrollOffset(tester), greaterThan(0), reason: 'the list must not jump to the top');
    await tester.pump(const Duration(milliseconds: 600)); // saved
    final saved = (await repo.load()).single.sections;
    expect(saved.length, 10, reason: 'the copy exists');
    final twins = [for (var i = 1; i < saved.length; i++) if (saved[i].name == saved[i - 1].name) i];
    expect(twins.length, 1, reason: 'exactly one section was copied, right after its original');
  });

  testWidgets('the name field lets go of the keyboard when you tap elsewhere or press Done', (tester) async {
    await open(tester);
    await tester.tap(find.byKey(const Key('song-name')));
    await tester.pump();
    expect(tester.testTextInput.isVisible, isTrue);
    await tester.tapAt(const Offset(200, 600)); // somewhere that is not a text field
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);

    await tester.tap(find.byKey(const Key('song-name')));
    await tester.pump();
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pumpAndSettle();
    expect(tester.testTextInput.isVisible, isFalse);
  });
}
