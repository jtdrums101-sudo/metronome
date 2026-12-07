// The whole interface in Windows-sized windows: from a small laptop to a big monitor, at
// normal and large text. Every tab must lay out without overflow, keep all its functions,
// and use the room (dial, section pane, sounds pane).
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/export/export_destination.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/settings_repository.dart';

import 'controller_test.dart' show testLibrary;

const songs = [
  Song(id: 's1', name: 'Blue Monk', sections: [
    SongSection(name: 'Verse', bars: 8, bpmStart: 100),
    SongSection(name: 'Chorus', bars: 4, bpmStart: 120, countInBars: 1),
    SongSection(name: 'Solo', bars: 8, bpmStart: 120, subdiv: 2, cue: CueWord.solo),
  ]),
  Song(id: 's2', name: 'Other tune', sections: [SongSection(name: 'Only', bars: 2)]),
];

const windows = <(String, Size)>[
  ('laptop 1366x768', Size(1366, 768)),
  ('full HD', Size(1920, 1080)),
  ('1440p', Size(2560, 1440)),
  ('1300 (pane starts)', Size(1300, 800)),
  ('1299 (inline)', Size(1299, 800)),
  ('900 (rail starts)', Size(900, 700)),
  ('short 1000x520', Size(1000, 520)),
];

class Rig {
  Rig(this.engine, this.songRepo);
  final FakeEngine engine;
  final MemorySongRepository songRepo;
}

Future<Rig> open(
  WidgetTester tester,
  Size size, {
  double textScale = 1.0,
  MemorySettingsRepository? settings,
  bool voice = true,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
  final engine = FakeEngine();
  final repo = MemorySongRepository(songs);
  await tester.pumpWidget(MetronomeApp(
    engine: engine,
    library: testLibrary,
    voice: voice ? const VoiceLibrary([10, 11, 12, 13]) : const VoiceLibrary([]),
    cues: voice ? const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13]) : const CueLibrary([]),
    songRepository: repo,
    playlistRepository: MemoryPlaylistRepository(),
    settingsRepository: settings,
    exportDestination: MemoryDestination(),
  ));
  await tester.pumpAndSettle();
  return Rig(engine, repo);
}

/// Brings something that a lazy list has not built yet (or scrolled away) into view.
Future<void> reveal(WidgetTester t, Finder f) async {
  if (f.evaluate().isNotEmpty) {
    await t.ensureVisible(f);
    await t.pumpAndSettle();
    return;
  }
  final scrollables = find.byType(Scrollable);
  for (var i = scrollables.evaluate().length - 1; i >= 0; i--) {
    for (final delta in [200.0, -200.0]) {
      try {
        await t.scrollUntilVisible(f, delta, scrollable: scrollables.at(i), maxScrolls: 40);
        return;
      } catch (_) {}
    }
  }
  fail('could not reach $f');
}

Future<void> tab(WidgetTester t, String name) async {
  await t.tap(find.text(name));
  await t.pumpAndSettle();
}

void main() {
  for (final (label, size) in windows) {
    group(label, () {
      testWidgets('Metronome: dial, all settings, nothing overflows', (tester) async {
        await open(tester, size);
        expect(find.byKey(const Key('tempo-dial')), findsOneWidget);
        for (final k in ['bpm-value', 'play-button', 'tap-tempo', 'signature-value', 'count-in-switch']) {
          await reveal(tester, find.byKey(Key(k)));
          expect(find.byKey(Key(k)), findsOneWidget, reason: k);
        }
        await reveal(tester, find.text('Subdivision'));
        expect(find.text('Subdivision'), findsOneWidget);
        await reveal(tester, find.byKey(const Key('count-in-switch')));
        expect(find.text('Voice'), findsWidgets);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Metronome: play, wheel, buttons, typed tempo with Enter', (tester) async {
        final r = await open(tester, size);
        await tester.tap(find.byKey(const Key('play-button')));
        await tester.pump();
        expect(r.engine.running, isTrue);
        await tester.tap(find.byKey(const Key('play-button')));
        await tester.pump();
        expect(r.engine.running, isFalse);

        final dial = find.byKey(const Key('tempo-dial'));
        final mouse = TestPointer(1, PointerDeviceKind.mouse);
        await tester.sendEventToBinding(mouse.hover(tester.getCenter(dial)));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, -100)));
        await tester.pump();
        expect(r.engine.song.single.bpmStart, 121, reason: 'wheel up = faster');
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
        await tester.sendEventToBinding(mouse.scroll(const Offset(0, 100)));
        await tester.pump();
        expect(r.engine.song.single.bpmStart, 119, reason: 'wheel down = slower');

        await tester.tap(find.byTooltip('Faster'));
        await tester.pump();
        expect(r.engine.song.single.bpmStart, 120);

        await tester.tap(find.byKey(const Key('bpm-value')));
        await tester.pumpAndSettle();
        await tester.enterText(find.byType(TextField), '88');
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect(r.engine.song.single.bpmStart, 88);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Songs: list, editor, sections, play', (tester) async {
        final r = await open(tester, size);
        await tab(tester, 'Songs');
        await tester.tap(find.text('Blue Monk'));
        await tester.pumpAndSettle();
        final split = size.width >= 1300;
        expect(find.byKey(const Key('section-panel')), split ? findsOneWidget : findsNothing);
        for (final k in ['song-name', 'song-play', 'export-song', 'delete-song']) {
          expect(find.byKey(Key(k)), findsOneWidget, reason: k);
        }
        await reveal(tester, find.byKey(const Key('section-row-2')));
        await reveal(tester, find.byKey(const Key('add-section')));
        await reveal(tester, find.byKey(const Key('song-loop')));
        await reveal(tester, find.byKey(const Key('section-row-0')));

        // edit the first section's name: in the pane when split, inline otherwise
        if (!split) {
          await tester.tap(find.byKey(const Key('section-row-0')));
          await tester.pumpAndSettle();
        }
        await tester.enterText(find.byKey(const Key('section-name-0')), 'Intro');
        await tester.pumpAndSettle();
        expect((await r.songRepo.load()).first.sections.first.name, 'Intro');

        // pick the second section: its settings show
        await reveal(tester, find.byKey(const Key('section-row-1')));
        await tester.tap(find.byKey(const Key('section-row-1')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('section-name-1')), findsOneWidget);
        if (split) {
          expect(find.byKey(const Key('section-name-0')), findsNothing, reason: 'the pane follows the selection');
        }

        await reveal(tester, find.byKey(const Key('play-section-1')));
        await tester.tap(find.byKey(const Key('play-section-1')));
        await tester.pump();
        expect(r.engine.running, isTrue, reason: 'play from a section');
        await tester.tap(find.byKey(const Key('song-play')));
        await tester.pump();
        expect(r.engine.running, isFalse);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Songs: Enter confirms a delete and Escape cancels one', (tester) async {
        final r = await open(tester, size);
        await tab(tester, 'Songs');
        await tester.tap(find.text('Other tune'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('delete-song')));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.escape);
        await tester.pumpAndSettle();
        expect(await r.songRepo.load(), hasLength(2));
        await tester.tap(find.byKey(const Key('delete-song')));
        await tester.pumpAndSettle();
        await tester.sendKeyEvent(LogicalKeyboardKey.enter);
        await tester.pumpAndSettle();
        expect((await r.songRepo.load()).map((s) => s.name), ['Blue Monk']);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Songs: export page opens', (tester) async {
        await open(tester, size);
        await tab(tester, 'Songs');
        await tester.tap(find.text('Blue Monk'));
        await tester.pumpAndSettle();
        await tester.tap(find.byKey(const Key('export-song')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('export-button')), findsOneWidget);
        expect(tester.takeException(), isNull);
      });

      testWidgets('Playlists: create and edit', (tester) async {
        await open(tester, size);
        await tab(tester, 'Playlists');
        await tester.tap(find.byKey(const Key('new-playlist')));
        await tester.pumpAndSettle();
        expect(find.byKey(const Key('playlist-name')), findsOneWidget);
        expect(find.byKey(const Key('add-song')), findsOneWidget);
        await tester.enterText(find.byKey(const Key('playlist-name')), 'Gig');
        await tester.pump();
        expect(tester.takeException(), isNull);
      });

      testWidgets('Sounds: every row, its settings and the voice', (tester) async {
        await open(tester, size);
        await tab(tester, 'Settings');
        for (final r in SoundRole.values) {
          expect(find.byKey(Key('row-${r.name}')), findsOneWidget, reason: r.label);
          expect(find.byKey(Key('preview-${r.name}')), findsOneWidget);
        }
        expect(find.byKey(const Key('voice-row')), findsOneWidget);
        final wide = size.width >= 900;
        expect(find.byKey(const Key('sounds-pane')), wide ? findsOneWidget : findsNothing);
        if (wide) {
          // the first click sound is open at once; pick another, the pane follows
          expect(find.byKey(const Key('reset-role')), findsOneWidget);
          await tester.tap(find.byKey(const Key('row-beat')));
          await tester.pumpAndSettle();
          expect(find.descendant(of: find.byKey(const Key('sounds-pane')), matching: find.text('Beat')), findsOneWidget);
          await tester.tap(find.byKey(const Key('voice-row')));
          await tester.pumpAndSettle();
          expect(find.byKey(const Key('reset-role')), findsNothing);
          expect(find.byType(SwitchListTile), findsWidgets, reason: 'the voice switches are in the pane');
        }
        expect(tester.takeException(), isNull);
      });
    });
  }

  testWidgets('large text on a laptop window: every tab still fits', (tester) async {
    await open(tester, const Size(1366, 768), textScale: 1.5);
    expect(tester.takeException(), isNull);
    for (final name in ['Songs', 'Playlists', 'Settings', 'Metronome']) {
      await tab(tester, name);
      expect(tester.takeException(), isNull, reason: name);
    }
  });

  testWidgets('a sound changed on the Sounds page is still there after a restart', (tester) async {
    final repo = MemorySettingsRepository();
    await open(tester, const Size(1920, 1080), settings: repo);
    await tab(tester, 'Settings');
    await tester.tap(find.byKey(const Key('row-beat')));
    await tester.pumpAndSettle();
    // pitch slider in the pane: drag it left
    final slider = find.descendant(of: find.byKey(const Key('sounds-pane')), matching: find.byType(Slider)).first;
    await tester.drag(slider, const Offset(-120, 0));
    await tester.pumpAndSettle();
    await tester.pump(const Duration(milliseconds: 50));
    final saved = Map.of(repo.settings);
    expect(((saved['roles'] as Map)['beat'] as Map)['semitones'], isNot(-4.0), reason: 'the change was written');

    await tester.pumpWidget(const SizedBox()); // close the app
    final r2 = await open(tester, const Size(1920, 1080), settings: repo);
    final semis = (saved['roles'] as Map)['beat']['semitones'] as num;
    expect(r2.engine.roles[SoundRole.beat]!.semitones, closeTo(semis.toDouble(), 1e-9));
  });
}
