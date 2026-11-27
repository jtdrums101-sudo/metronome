// Android draws the app behind its navigation bar. Sheets and full-screen lists must leave
// room for it, or their last buttons cannot be reached. (Simulated here with a 60 px inset.)
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/playlists/playlist.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/tuner/mic_permission.dart';
import 'package:metronome_app/tuner/pitch_source.dart';

import 'controller_test.dart' show testLibrary;

const screen = Size(400, 800);
const navBar = 60.0;
const limit = 800 - navBar;

final song = Song(id: 's', name: 'Song', sections: [
  for (var i = 0; i < 4; i++) SongSection(name: 'Part $i', bars: 8, cue: CueWord.verse),
]);

Future<void> pump(WidgetTester tester) async {
  tester.view.physicalSize = screen;
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = const FakeViewPadding(bottom: navBar);
  tester.view.viewPadding = const FakeViewPadding(bottom: navBar);
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MetronomeApp(
    engine: FakeEngine(),
    library: testLibrary,
    cues: const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
    voice: const VoiceLibrary([1, 2, 3, 4]),
    songRepository: MemorySongRepository([song]),
    playlistRepository: MemoryPlaylistRepository(
        [const Playlist(id: 'p', name: 'Gig', songIds: ['s', 's', 's', 's', 's'])]),
    pitchSource: FakePitchSource(),
    microphone: FakeMicrophonePermission(),
    enableTuner: true,
  ));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a settings sheet: Done is above the navigation bar', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('tile-voice')));
    await tester.pumpAndSettle();
    final done = tester.getRect(find.byKey(const Key('sheet-done')));
    expect(done.bottom, lessThanOrEqualTo(limit - 8), reason: 'Done must not sit under the bar');
  });

  testWidgets('a choice list scrolls clear of the navigation bar', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Song').first);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('section-row-0')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Voice announces'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(SingleChildScrollView).last, const Offset(0, -900));
    await tester.pumpAndSettle();
    final last = tester.getRect(find.byKey(const Key('choice-End')));
    expect(last.bottom, lessThanOrEqualTo(limit), reason: 'the last choice can be reached');
  });

  testWidgets('a full-screen list (playlist editor) ends above the navigation bar', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Playlists'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gig'));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    final last = tester.getRect(find.byKey(const Key('pause-text')));
    expect(last.bottom, lessThanOrEqualTo(limit), reason: 'the last setting can be reached');
    await tester.pageBack();
    await tester.pumpAndSettle();
  });

  testWidgets('the tuning list of the tuner scrolls clear of the navigation bar', (tester) async {
    await pump(tester);
    await tester.tap(find.text('Tuner'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.byKey(const Key('tuning-card')));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(Scrollable).last, const Offset(0, -2000));
    await tester.pumpAndSettle();
    final last = tester.getRect(find.byKey(const Key('tuning-bass')));
    expect(last.bottom, lessThanOrEqualTo(limit), reason: 'the last tuning can be chosen');
    await tester.tapAt(const Offset(200, 40)); // close the list
    await tester.pumpAndSettle();
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the keyboard also pushes a short sheet up', (tester) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('tile-count-in')));
    await tester.pumpAndSettle();
    tester.view.viewInsets = const FakeViewPadding(bottom: 300);
    tester.view.padding = FakeViewPadding.zero; // the nav bar is covered by the keyboard
    await tester.pumpAndSettle();
    final done = tester.getRect(find.byKey(const Key('sheet-done')));
    expect(done.bottom, lessThanOrEqualTo(800 - 300), reason: 'above the keyboard');
  });
}
