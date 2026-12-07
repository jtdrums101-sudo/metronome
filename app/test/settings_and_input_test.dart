import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/export/export_destination.dart';
import 'package:metronome_app/export/export_options.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/metronome_controller.dart';
import 'package:metronome_app/state/settings_repository.dart';
import 'package:metronome_app/ui/tempo_dial.dart';

import 'controller_test.dart' show testLibrary;

MetronomeController make(MemorySettingsRepository repo) =>
    MetronomeController(FakeEngine(), testLibrary, settings: repo);

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 20));

void main() {
  group('settings are saved and restored', () {
    test('what the user changes is there after a restart', () async {
      final repo = MemorySettingsRepository();
      final a = make(repo);
      await a.restore();
      a.setBpm(93);
      a.setSignature(7, 8);
      a.setGroups([2, 2, 3]);
      a.setSubdivision(3);
      a.setCountInEnabled(true);
      a.setCountInBars(2);
      a.setCuesEnabled(false);
      a.updateRole(SoundRole.beat, const RoleSettings(soundId: 2, semitones: -7, decayMs: 120, gain: 0.5));
      a.setExportPrefs(const ExportOptions(format: ExportFormat.flac24, sampleRate: 44100, mono: true));
      await settle();

      final b = make(repo);
      await b.restore();
      expect((b.bpm, b.num, b.den, b.subdiv), (93, 7, 8, 3));
      expect(b.groups, [2, 2, 3]);
      expect((b.countInEnabled, b.countInBars), (true, 2));
      expect(b.cuesEnabled, isFalse);
      final r = b.role(SoundRole.beat);
      expect((r.soundId, r.semitones, r.decayMs, r.gain), (2, -7, 120, 0.5));
      expect(b.exportPrefs.format, ExportFormat.flac24);
      expect((b.exportPrefs.sampleRate, b.exportPrefs.mono), (44100, true));
      a.dispose();
      b.dispose();
    });

    test('the restored sound is also what the engine plays', () async {
      final repo = MemorySettingsRepository();
      final a = make(repo);
      await a.restore();
      a.updateRole(SoundRole.accent, const RoleSettings(soundId: 1, semitones: 3));
      await settle();
      final engine = FakeEngine();
      final b = MetronomeController(engine, testLibrary, settings: repo);
      await b.restore();
      expect(engine.roles[SoundRole.accent]!.soundId, 1);
      a.dispose();
      b.dispose();
    });

    test('nothing saved yet: the defaults (claves warm, accent 0, beat -4)', () async {
      final c = make(MemorySettingsRepository());
      await c.restore();
      expect(c.bpm, 120);
      expect(c.role(SoundRole.beat).semitones, -4);
      expect(c.role(SoundRole.accent).semitones, 0);
      c.dispose();
    });

    test('damaged or out-of-range values fall back or are clamped', () async {
      final repo = MemorySettingsRepository({
        'bpm': 9999,
        'num': 'seven',
        'den': 5,
        'subdiv': -3,
        'groups': [1, 1],
        'roles': {
          'beat': {'sound': 'no-such-sound', 'semitones': 500, 'gain': 'loud'},
          'sub': 'nonsense',
        },
        'export': {'format': 'nope', 'sampleRate': 12345},
      });
      final c = make(repo);
      await c.restore();
      expect(c.bpm, maxBpm);
      expect(c.num, 4);
      expect(c.den, 4);
      expect(c.subdiv, 1);
      expect(c.groups, isEmpty, reason: 'groups that do not add up to the beats are dropped');
      expect(c.role(SoundRole.beat).semitones, 24);
      expect(c.role(SoundRole.beat).soundId, c.defaultFor(SoundRole.beat).soundId);
      expect(c.role(SoundRole.beat).gain, c.defaultFor(SoundRole.beat).gain);
      expect(c.exportPrefs.format, ExportFormat.wav24);
      expect(c.exportPrefs.sampleRate, 48000);
      c.dispose();
    });

    test('nothing is written before the saved settings were read', () async {
      final repo = MemorySettingsRepository({'bpm': 77});
      final c = make(repo);
      c.setBpm(150); // too early: must not overwrite the saved file with defaults
      await settle();
      expect(repo.saveCount, 0);
      await c.restore();
      expect(c.bpm, 77);
      c.dispose();
    });

    test('quick successive changes are all saved, the last one wins', () async {
      final repo = MemorySettingsRepository();
      final c = make(repo);
      await c.restore();
      for (var i = 100; i < 140; i++) {
        c.setBpm(i);
      }
      await settle();
      await settle();
      expect(repo.settings['bpm'], 139);
      c.dispose();
    });
  });

  group('mouse wheel on the tempo dial', () {
    Future<List<int>> wheel(WidgetTester tester, List<double> dys) async {
      final seen = <int>[];
      var bpm = 120;
      await tester.pumpWidget(MaterialApp(
        home: Center(
          child: StatefulBuilder(
            builder: (context, set) => TempoDial(
              bpm: bpm,
              size: 200,
              center: const SizedBox(),
              onChanged: (v) {
                seen.add(v);
                set(() => bpm = v);
              },
            ),
          ),
        ),
      ));
      final pointer = TestPointer(1, PointerDeviceKind.mouse);
      await tester.sendEventToBinding(pointer.hover(tester.getCenter(find.byType(TempoDial))));
      for (final dy in dys) {
        await tester.sendEventToBinding(pointer.scroll(Offset(0, dy)));
      }
      return seen;
    }

    testWidgets('scroll up raises the tempo by 1 per notch', (tester) async {
      expect(await wheel(tester, [-100, -100, -100]), [121, 122, 123]);
    });

    testWidgets('scroll down lowers it', (tester) async {
      expect(await wheel(tester, [100, 100]), [119, 118]);
    });

    testWidgets('a smooth touchpad adds up to one BPM per 100 px', (tester) async {
      expect(await wheel(tester, List.filled(10, -10.0)), [121]);
    });
  });

  group('Enter confirms', () {
    Future<List<Song>> openSongs(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1200, 800);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final repo = MemorySongRepository(const [
        Song(id: 's1', name: 'Two parts', sections: [SongSection(name: 'Verse', bars: 8)]),
      ]);
      await tester.pumpWidget(MetronomeApp(
        engine: FakeEngine(),
        library: testLibrary,
        songRepository: repo,
        exportDestination: MemoryDestination(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Two parts'));
      await tester.pumpAndSettle();
      return repo.load();
    }

    testWidgets('a delete confirmation takes Enter', (tester) async {
      final repo = await openSongs(tester);
      expect(repo, hasLength(1));
      await tester.tap(find.byKey(const Key('delete-song')));
      await tester.pumpAndSettle();
      expect(find.text('Delete song?'), findsOneWidget);
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Delete song?'), findsNothing);
      expect(find.byKey(const Key('no-selection')), findsOneWidget, reason: 'the song was deleted');
    });

    testWidgets('Enter confirms wherever the focus is, even on Cancel', (tester) async {
      await openSongs(tester);
      await tester.tap(find.byKey(const Key('delete-song')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.tab); // focus moves to Cancel
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('Delete song?'), findsNothing);
      expect(find.byKey(const Key('no-selection')), findsOneWidget, reason: 'Enter confirmed, not cancelled');
    });

    testWidgets('Escape cancels', (tester) async {
      await openSongs(tester);
      await tester.tap(find.byKey(const Key('delete-song')));
      await tester.pumpAndSettle();
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Delete song?'), findsNothing);
      expect(find.byKey(const Key('no-selection')), findsNothing, reason: 'the song is still there');
    });

    testWidgets('typing a tempo and pressing Enter sets it', (tester) async {
      await openSongs(tester);
      await tester.tap(find.text('Metronome'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bpm-value')));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), '99');
      await tester.sendKeyEvent(LogicalKeyboardKey.enter);
      await tester.pumpAndSettle();
      expect(find.text('99'), findsWidgets);
    });
  });
}
