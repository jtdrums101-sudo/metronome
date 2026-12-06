import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/songs_controller.dart';
import 'package:metronome_app/ui/song_text_page.dart';
import 'package:metronome_app/ui/tap_along_page.dart';

import 'controller_test.dart' show testLibrary;

Future<SongsController> controller() async {
  final c = SongsController(MemorySongRepository());
  await c.load();
  addTearDown(c.dispose);
  return c;
}

void phone(WidgetTester tester, [Size size = const Size(400, 900)]) {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
}

/// Shows [page] and returns what it pops with.
Future<void> show(
  WidgetTester tester,
  Widget page,
  void Function(Object? result) onResult,
) async {
  await tester.pumpWidget(
    MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: TextButton(
            key: const Key('open'),
            onPressed: () async => onResult(
              await Navigator.of(context)
                  .push<Song>(MaterialPageRoute(builder: (_) => page)),
            ),
            child: const Text('open'),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.byKey(const Key('open')));
  await tester.pumpAndSettle();
}

String text(WidgetTester tester, String key) =>
    tester.widget<Text>(find.byKey(Key(key))).data ?? '';

void main() {
  group('New song chooser', () {
    Future<void> openApp(
      WidgetTester tester, {
      Size size = const Size(400, 900),
    }) async {
      phone(tester, size);
      await tester.pumpWidget(
        MetronomeApp(
          engine: FakeEngine(),
          library: testLibrary,
          songRepository: MemorySongRepository(),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();
    }

    testWidgets('offers Blank, Type it and Tap along, from every New button', (
      tester,
    ) async {
      await openApp(tester);
      await tester.tap(find.byKey(const Key('create-first-song')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('new-blank')), findsOneWidget);
      expect(find.byKey(const Key('new-type')), findsOneWidget);
      expect(find.byKey(const Key('new-tap')), findsOneWidget);
      await tester.tapAt(const Offset(200, 20)); // dismiss
      await tester.pumpAndSettle();
      expect(
        find.text('No songs yet'),
        findsOneWidget,
        reason: 'nothing was created',
      );
    });

    testWidgets('Type it: type, create, and the song opens in the editor', (
      tester,
    ) async {
      await openApp(tester, size: const Size(400, 2400));
      await tester.tap(find.byKey(const Key('create-first-song')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-type')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('song-text')),
        'Count-in 2 Intro 8, Verse 16, Chorus 16',
      );
      await tester.enterText(find.byKey(const Key('type-name')), 'My new tune');
      await tester.pump();
      await tester.tap(find.byKey(const Key('type-create')));
      await tester.pumpAndSettle();
      expect(
        find.text('Edit song'),
        findsOneWidget,
        reason: 'the song editor opened',
      );
      expect(
        tester
            .widget<TextField>(find.byKey(const Key('song-name')))
            .controller!
            .text,
        'My new tune',
      );
      expect(find.text('Intro'), findsWidgets);
    });

    testWidgets('Tap along from the chooser opens the tempo step', (
      tester,
    ) async {
      await openApp(tester);
      await tester.tap(find.byKey(const Key('create-first-song')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-tap')));
      await tester.pumpAndSettle();
      expect(find.text('Tempo of the song'), findsOneWidget);
    });

    testWidgets('on a wide window the new song is selected beside the list', (
      tester,
    ) async {
      await openApp(tester, size: const Size(1200, 900));
      await tester.tap(find.byKey(const Key('new-song')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('new-type')));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.byKey(const Key('song-text')),
        'Verse 8, Chorus 8',
      );
      await tester.pump();
      await tester.tap(find.byKey(const Key('type-create')));
      await tester.pumpAndSettle();
      expect(
        find.byKey(const Key('song-name')),
        findsOneWidget,
        reason: 'the editor is in the right-hand pane',
      );
      expect(
        find.byKey(const Key('new-song')),
        findsOneWidget,
        reason: 'and the list is still there',
      );
    });
  });

  group('Type it', () {
    void tall(WidgetTester tester) => phone(tester, const Size(400, 2400));
    testWidgets('a live preview follows the text', (tester) async {
      tall(tester);
      final songs = await controller();
      await show(tester, SongTextPage(songs: songs), (_) {});
      expect(find.byKey(const Key('type-empty')), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('type-create')))
            .onPressed,
        isNull,
        reason: 'nothing to create yet',
      );
      await tester.enterText(
        find.byKey(const Key('song-text')),
        '120 bpm\nIntro 4, Verse, Chorus 16 x2',
      );
      await tester.pump();
      expect(find.byKey(const Key('type-row-0')), findsOneWidget);
      expect(
        find.byKey(const Key('type-row-3')),
        findsOneWidget,
        reason: 'intro, verse and two choruses',
      );
      expect(text(tester, 'type-summary'), startsWith('4 sections · 52 bars'));
      expect(
        find.byKey(const Key('type-usual-note')),
        findsOneWidget,
        reason: 'the verse length was not typed',
      );
      expect(find.textContaining('16 bars (usual)'), findsOneWidget);
    });

    testWidgets(
      'tap a name and it is added, with a comma where one is needed; all ten are offered',
      (tester) async {
        tall(tester);
        final songs = await controller();
        await show(tester, SongTextPage(songs: songs), (_) {});
        for (final c in CueWord.values) {
          expect(
            find.byKey(Key('chip-${c.name}')),
            findsOneWidget,
            reason: c.label,
          );
        }
        await tester.tap(find.byKey(const Key('chip-intro')));
        await tester.tap(find.byKey(const Key('chip-verse')));
        await tester.tap(find.byKey(const Key('chip-preChorus')));
        await tester.tap(find.byKey(const Key('chip-chorus')));
        await tester.pump();
        expect(
          tester
              .widget<TextField>(find.byKey(const Key('song-text')))
              .controller!
              .text,
          'Intro, Verse, Pre-chorus, Chorus ',
        );
        expect(find.byKey(const Key('type-row-3')), findsOneWidget);
      },
    );

    testWidgets(
      'Count-in 2 Intro 8: only the intro counts in, and the preview says so',
      (tester) async {
        tall(tester);
        final songs = await controller();
        Object? result;
        await show(tester, SongTextPage(songs: songs), (r) => result = r);
        await tester.enterText(
          find.byKey(const Key('song-text')),
          'Count-in 2 Intro 8, Verse 16, Chorus 16, Outro 4',
        );
        await tester.pump();
        expect(find.byKey(const Key('type-countin-0')), findsOneWidget);
        expect(find.text('Count-in 2'), findsOneWidget);
        expect(find.byKey(const Key('type-countin-1')), findsNothing);
        expect(find.byKey(const Key('type-countin-2')), findsNothing);
        await tester.tap(find.byKey(const Key('type-create')));
        await tester.pumpAndSettle();
        final song = result as Song;
        expect(song.sections.map((s) => s.name), [
          'Intro',
          'Verse',
          'Chorus',
          'Outro',
        ]);
        expect(song.sections.map((s) => s.bars), [8, 16, 16, 4]);
        expect(song.sections.map((s) => s.countInBars), [2, 0, 0, 0]);
        expect(song.sections.map((s) => s.cue), [
          CueWord.intro,
          CueWord.verse,
          CueWord.chorus,
          CueWord.outro,
        ]);
        expect(songs.byId(song.id), isNotNull, reason: 'the song is saved');
      },
    );

    testWidgets('nothing counts in unless asked: not even the first section', (
      tester,
    ) async {
      tall(tester);
      final songs = await controller();
      Object? result;
      await show(tester, SongTextPage(songs: songs), (r) => result = r);
      await tester.enterText(
        find.byKey(const Key('song-text')),
        'Intro 8, Verse 16',
      );
      await tester.pump();
      expect(find.byKey(const Key('type-countin-0')), findsNothing);
      await tester.tap(find.byKey(const Key('type-create')));
      await tester.pumpAndSettle();
      expect((result as Song).sections.map((s) => s.countInBars), [0, 0]);
    });

    testWidgets('mistakes are explained and the rest still works', (
      tester,
    ) async {
      tall(tester);
      final songs = await controller();
      await show(tester, SongTextPage(songs: songs), (_) {});
      await tester.enterText(
        find.byKey(const Key('song-text')),
        'Intro 4, 16, Verse 8',
      );
      await tester.pump();
      expect(find.byKey(const Key('type-issue')), findsOneWidget);
      expect(find.textContaining('needs a section name'), findsOneWidget);
      expect(
        find.byKey(const Key('type-row-1')),
        findsOneWidget,
        reason: 'the good parts are kept',
      );
      expect(
        tester
            .widget<FilledButton>(find.byKey(const Key('type-create')))
            .onPressed,
        isNotNull,
      );
    });

    testWidgets('the help sheet explains the shorthand', (tester) async {
      phone(tester);
      final songs = await controller();
      await show(tester, SongTextPage(songs: songs), (_) {});
      await tester.tap(find.byKey(const Key('type-help')));
      await tester.pumpAndSettle();
      expect(find.text('How to type a song'), findsOneWidget);
      expect(find.text('Count-in 2 Intro 8'), findsOneWidget);
      expect(find.textContaining('announced by the voice'), findsOneWidget);
    });

    testWidgets('an empty name becomes "New song"', (tester) async {
      phone(tester);
      final songs = await controller();
      Object? result;
      await show(tester, SongTextPage(songs: songs), (r) => result = r);
      await tester.enterText(find.byKey(const Key('type-name')), '   ');
      await tester.enterText(find.byKey(const Key('song-text')), 'Verse 4');
      await tester.pump();
      await tester.tap(find.byKey(const Key('type-create')));
      await tester.pumpAndSettle();
      expect((result as Song).name, 'New song');
    });

    testWidgets('no overflow on a small phone, with a long song and errors', (
      tester,
    ) async {
      phone(tester, const Size(360, 640));
      final songs = await controller();
      await show(tester, SongTextPage(songs: songs), (_) {});
      await tester.enterText(
        find.byKey(const Key('song-text')),
        '${List.generate(14, (i) => 'Count-in 2 Pre-chorus ${i + 3} @1${i}0 7/8').join(', ')}, 99, x2',
      );
      await tester.pump();
      expect(tester.takeException(), isNull);
      await tester.drag(
        find.byType(Scrollable).hitTestable().first,
        const Offset(0, -3000),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });

  group('Tap along', () {
    Duration fakeNow(WidgetTester tester) => Duration(
      microseconds: tester.binding.clock.now().microsecondsSinceEpoch,
    );

    Future<SongsController> open(
      WidgetTester tester,
      void Function(Object? r) onResult, {
      Size? size,
    }) async {
      phone(tester, size ?? const Size(400, 900));
      final songs = await controller();
      await show(
        tester,
        TapAlongPage(songs: songs, clock: () => fakeNow(tester)),
        onResult,
      );
      return songs;
    }

    Future<void> tap(
      WidgetTester tester,
      String key, [
      double after = 0,
    ]) async {
      await tester.tap(find.byKey(Key(key)));
      await tester.pump(Duration(milliseconds: (after * 1000).round()));
    }

    testWidgets('the tempo can be typed, stepped or tapped', (tester) async {
      await open(tester, (_) {});
      expect(text(tester, 'tap-bpm-value'), '120');
      await tester.tap(find.byKey(const Key('tap-bpm')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '93');
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();
      expect(text(tester, 'tap-bpm-value'), '93');
      await tester.tap(find.byTooltip('Faster'));
      await tester.pump();
      expect(text(tester, 'tap-bpm-value'), '94');
      // tapping it instead
      await tap(tester, 'tap-toggle-pad');
      expect(find.byKey(const Key('tap-pad')), findsOneWidget);
      for (var i = 0; i < 6; i++) {
        await tap(tester, 'tap-pad', 0.6); // 100 BPM
      }
      expect(text(tester, 'tap-bpm-value'), '100');
      expect(text(tester, 'tap-pad-hint'), 'Keep tapping to refine it');
    });

    testWidgets('the time signature can be chosen', (tester) async {
      await open(tester, (_) {});
      for (final (n, d) in [
        (2, 4),
        (3, 4),
        (4, 4),
        (5, 4),
        (6, 8),
        (7, 8),
        (8, 8),
        (12, 8),
      ]) {
        expect(find.byKey(Key('tap-meter-$n-$d')), findsOneWidget);
      }
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const Key('tap-meter-4-4')))
            .selected,
        isTrue,
      );
      await tap(tester, 'tap-meter-3-4');
      expect(
        tester
            .widget<ChoiceChip>(find.byKey(const Key('tap-meter-3-4')))
            .selected,
        isTrue,
      );
    });

    testWidgets(
      'all ten section types are buttons, and the first tap starts the clock',
      (tester) async {
        await open(tester, (_) {});
        await tap(tester, 'tap-next');
        for (final c in CueWord.values) {
          expect(
            find.byKey(Key('tap-${c.name}')),
            findsOneWidget,
            reason: c.label,
          );
        }
        expect(text(tester, 'tap-clock'), '0:00');
        await tester.pump(const Duration(seconds: 5));
        expect(
          text(tester, 'tap-clock'),
          '0:00',
          reason: 'not started until the first tap',
        );
        await tap(tester, 'tap-intro', 5.2);
        expect(text(tester, 'tap-status'), 'Now: Intro · 1 section so far');
        expect(text(tester, 'tap-clock'), startsWith('0:05'));
        await tap(tester, 'tap-verse', 1);
        expect(text(tester, 'tap-status'), 'Now: Verse · 2 sections so far');
      },
    );

    testWidgets(
      'a known tempo is kept: the song comes out at exactly that tempo',
      (tester) async {
        Object? result;
        final songs = await open(tester, (r) => result = r);
        await tap(tester, 'tap-next');
        // 120 BPM in 4/4: a bar is 2 s. Intro 4 bars, Verse 16, Chorus 16, Outro 4
        await tap(tester, 'tap-intro', 8.1);
        await tap(tester, 'tap-verse', 32.0);
        await tap(tester, 'tap-chorus', 32.2);
        await tap(tester, 'tap-outro', 8.0);
        await tap(tester, 'tap-done');
        await tester.pumpAndSettle();
        expect(
          text(tester, 'tap-result-summary'),
          '4 sections · 40 bars · 120 BPM · 4/4',
        );
        expect(
          tester.widget<SwitchListTile>(find.byKey(const Key('tap-fit'))).value,
          isFalse,
          reason: 'a typed tempo is kept',
        );
        expect(text(tester, 'tap-bars-0'), '4 bars');
        expect(text(tester, 'tap-bars-1'), '16 bars');
        await tester.enterText(find.byKey(const Key('tap-name')), 'Heard it');
        await tap(tester, 'tap-create');
        await tester.pumpAndSettle();
        final song = result as Song;
        expect(song.name, 'Heard it');
        expect(song.sections.map((s) => s.name), [
          'Intro',
          'Verse',
          'Chorus',
          'Outro',
        ]);
        expect(song.sections.map((s) => s.bars), [4, 16, 16, 4]);
        expect(song.sections.map((s) => s.bpmStart).toSet(), {120.0});
        expect(song.sections.map((s) => s.cue), [
          CueWord.intro,
          CueWord.verse,
          CueWord.chorus,
          CueWord.outro,
        ]);
        expect(song.sections.map((s) => s.countInBars).toSet(), {
          0,
        }, reason: 'no count-ins');
        expect(songs.byId(song.id), isNotNull);
      },
    );

    testWidgets(
      'a tapped tempo is fitted to whole bars by default, and the switch undoes that',
      (tester) async {
        await open(tester, (_) {});
        await tap(tester, 'tap-toggle-pad');
        for (var i = 0; i < 6; i++) {
          await tap(tester, 'tap-pad', 0.5); // 120
        }
        await tap(tester, 'tap-next');
        // really 118 BPM: a bar is 2.0339 s; 60 bars of verse, 60 of chorus, 4 of outro
        await tap(tester, 'tap-verse', 60 * 2.0339);
        await tap(tester, 'tap-chorus', 60 * 2.0339);
        await tap(tester, 'tap-outro', 4 * 2.0339);
        await tap(tester, 'tap-done');
        await tester.pumpAndSettle();
        expect(
          tester.widget<SwitchListTile>(find.byKey(const Key('tap-fit'))).value,
          isTrue,
        );
        expect(text(tester, 'tap-bars-0'), '60 bars');
        expect(text(tester, 'tap-bars-1'), '60 bars');
        expect(text(tester, 'tap-result-summary'), contains('118'));
        await tap(tester, 'tap-fit');
        expect(
          text(tester, 'tap-bars-0'),
          '61 bars',
          reason: 'at the tapped tempo the sections round differently',
        );
      },
    );

    testWidgets('bars can be corrected on the result page', (tester) async {
      Object? result;
      await open(tester, (r) => result = r);
      await tap(tester, 'tap-next');
      await tap(tester, 'tap-verse', 32.0);
      await tap(tester, 'tap-chorus', 32.0);
      await tap(tester, 'tap-done');
      await tester.pumpAndSettle();
      await tap(tester, 'tap-bars-plus-0');
      await tap(tester, 'tap-bars-plus-0');
      await tap(tester, 'tap-bars-minus-1');
      expect(text(tester, 'tap-bars-0'), '18 bars');
      expect(text(tester, 'tap-bars-1'), '15 bars');
      expect(
        text(tester, 'tap-result-summary'),
        startsWith('2 sections · 33 bars'),
      );
      await tap(tester, 'tap-create');
      await tester.pumpAndSettle();
      expect((result as Song).sections.map((s) => s.bars), [18, 15]);
    });

    testWidgets('the meter sets the bar length', (tester) async {
      await open(tester, (_) {});
      await tap(tester, 'tap-meter-3-4');
      await tap(tester, 'tap-next');
      await tap(tester, 'tap-verse', 24.0); // 3/4 at 120: a bar is 1.5 s
      await tap(tester, 'tap-done');
      await tester.pumpAndSettle();
      expect(text(tester, 'tap-bars-0'), '16 bars');
      expect(text(tester, 'tap-result-summary'), endsWith('3/4'));
    });

    testWidgets(
      'undo removes the last tap, and a mistake at the start resets the clock',
      (tester) async {
        await open(tester, (_) {});
        await tap(tester, 'tap-next');
        expect(
          tester
              .widget<TextButton>(find.byKey(const Key('tap-undo')))
              .onPressed,
          isNull,
        );
        await tap(tester, 'tap-chorus', 4);
        await tap(tester, 'tap-bridge', 3);
        await tap(tester, 'tap-undo');
        expect(text(tester, 'tap-status'), 'Now: Chorus · 1 section so far');
        await tap(tester, 'tap-undo');
        expect(
          text(tester, 'tap-clock'),
          '0:00',
          reason: 'no taps left: the clock starts again with the next one',
        );
        expect(text(tester, 'tap-status'), startsWith('Start the song'));
      },
    );

    testWidgets(
      'Done with nothing tapped says so; Start over goes back to the tempo',
      (tester) async {
        await open(tester, (_) {});
        await tap(tester, 'tap-next');
        await tap(tester, 'tap-done');
        expect(find.text('Tap at least one section first.'), findsOneWidget);
        await tap(tester, 'tap-restart');
        await tester.pumpAndSettle();
        expect(find.text('Tempo of the song'), findsOneWidget);
      },
    );

    testWidgets('no overflow on a small phone through every step', (
      tester,
    ) async {
      await open(tester, (_) {}, size: const Size(360, 640));
      await tap(tester, 'tap-toggle-pad');
      expect(tester.takeException(), isNull);
      await tester.drag(
        find.byType(Scrollable).hitTestable().first,
        const Offset(0, -600),
      );
      await tester.pump();
      await tap(tester, 'tap-next');
      await tap(tester, 'tap-solo', 3);
      await tap(tester, 'tap-preChorus', 3);
      expect(tester.takeException(), isNull);
      await tap(tester, 'tap-done');
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      await tester.drag(
        find.byType(Scrollable).hitTestable().first,
        const Offset(0, -900),
      );
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    });
  });
}
