import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/export/export_destination.dart';
import 'package:metronome_app/export/export_options.dart';
import 'package:metronome_app/export/song_exporter.dart';
import 'package:metronome_app/playlists/playlist.dart';
import 'package:metronome_app/playlists/playlist_repository.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';
import 'package:metronome_app/state/metronome_controller.dart';

import 'controller_test.dart' show testLibrary;

Song song(String id, String name, {int bars = 4, CueWord? cue}) =>
    Song(id: id, name: name, sections: [SongSection(name: 'A', bars: bars, bpmStart: 120, cue: cue)]);

Archive unzip(Uint8List bytes) => ZipDecoder().decodeBytes(bytes);

void main() {
  group('uniqueStems', () {
    test('repeated names get a number, ignoring case', () {
      expect(uniqueStems(['Intro', 'Verse', 'intro', 'Intro', 'Verse']),
          ['Intro', 'Verse', 'intro (2)', 'Intro (3)', 'Verse (2)']);
      expect(uniqueStems([]), isEmpty);
      expect(uniqueStems(['a', 'a (2)', 'a']), ['a', 'a (2)', 'a (3)'], reason: 'never collides with a numbered name');
    });
  });

  group('SongExporter.exportMany', () {
    late FakeEngine engine;
    late MetronomeController c;
    late MemoryDestination dest;
    late SongExporter exporter;
    late Directory tmp;

    setUp(() {
      engine = FakeEngine();
      c = MetronomeController(engine, testLibrary,
          voice: const VoiceLibrary([10, 11, 12, 13]), cues: const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 20]));
      dest = MemoryDestination();
      tmp = Directory.systemTemp.createTempSync('batch_export');
      exporter = SongExporter(controller: c, destination: dest, tempDir: () async => tmp);
    });
    tearDown(() {
      c.dispose();
      tmp.deleteSync(recursive: true);
    });

    test('several songs go into one zip, each file named after its song, same settings for all', () async {
      final r = await exporter.exportMany(
        [song('a', 'Blue Monk'), song('b', 'Odd meter'), song('c', 'Ramp')],
        const ExportOptions(format: ExportFormat.wav24, mono: true, includeClick: true, includeVoice: false, includeCues: true),
      );
      expect(r, isNotNull);
      expect(r!.fileName, 'MetronomeX songs.zip');
      expect(r.count, 3);
      expect(dest.lastRequest!.mimeType, 'application/zip');
      expect(r.fileNames, ['Blue Monk - click.wav', 'Odd meter - click.wav', 'Ramp - click.wav']);
      final zip = unzip(dest.saved['MetronomeX songs.zip']!);
      expect(zip.files.map((f) => f.name), ['Blue Monk - click.wav', 'Odd meter - click.wav', 'Ramp - click.wav']);
      for (final f in zip.files) {
        expect(f.size, 1000, reason: '${f.name} holds the bytes the engine wrote');
      }
      expect(engine.lastExport, (format: AudioFileFormat.wav, bits: 24, sampleRate: 48000, channels: 1),
          reason: 'every song was rendered with the chosen settings');
      expect(tmp.listSync(), isEmpty, reason: 'temporary renders are deleted');
      expect(engine.song.length, 1, reason: 'the live metronome is put back');
    });

    test('on Windows (folder mode) several songs are saved as separate files, no zip', () async {
      dest.folderMode = true;
      final r = await exporter.exportMany(
        [song('a', 'Blue Monk'), song('b', 'Odd meter'), song('c', 'Blue Monk')],
        const ExportOptions(format: ExportFormat.wav24, includeClick: true, includeVoice: false, includeCues: false),
      );
      expect(r, isNotNull);
      expect(r!.asFolder, isTrue);
      expect(r.savedTo, '/saved/folder');
      expect(r.count, 3);
      expect(r.fileNames, ['Blue Monk - click.wav', 'Odd meter - click.wav', 'Blue Monk - click (2).wav']);
      expect(dest.folderSaved.keys, ['Blue Monk - click.wav', 'Odd meter - click.wav', 'Blue Monk - click (2).wav']);
      expect(dest.saved, isEmpty, reason: 'nothing was zipped');
      for (final b in dest.folderSaved.values) {
        expect(b.length, 1000);
      }
      expect(r.bytes, 3000);
    });

    test('folder mode: cancelling the folder dialog saves nothing; a failure is explained', () async {
      dest.folderMode = true;
      dest.cancel = true;
      expect(await exporter.exportMany([song('a', 'A'), song('b', 'B')], const ExportOptions()), isNull);
      expect(dest.folderSaved, isEmpty);
      dest.cancel = false;
      dest.failWith = 'disk full';
      await expectLater(
          exporter.exportMany([song('a', 'A'), song('b', 'B')], const ExportOptions()),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('disk full'))));
    });

    test('folder mode: one song is still an ordinary single-file save', () async {
      dest.folderMode = true;
      final r = await exporter.exportMany([song('a', 'Solo')], const ExportOptions());
      expect(r!.asFolder, isFalse);
      expect(dest.saved.keys.single, startsWith('Solo - click.'));
      expect(dest.folderSaved, isEmpty);
    });

    test('freeName never overwrites: a number is added to the end of the name', () {
      final taken = {'a - click.wav', 'a - click (2).wav', 'b'};
      expect(freeName('c - click.wav', taken.contains), 'c - click.wav');
      expect(freeName('a - click.wav', taken.contains), 'a - click (3).wav');
      expect(freeName('b', taken.contains), 'b (2)');
    });

    test('freeName on a real folder keeps the files already there', () async {
      final dir = Directory.systemTemp.createTempSync('folder_write');
      addTearDown(() => dir.deleteSync(recursive: true));
      File('${dir.path}${Platform.pathSeparator}A - click.wav').writeAsStringSync('old');
      final written = <String>[];
      for (final n in ['A - click.wav', 'B - click.wav']) {
        final name = freeName(n, (x) => File('${dir.path}${Platform.pathSeparator}$x').existsSync());
        File('${dir.path}${Platform.pathSeparator}$name').writeAsStringSync('new');
        written.add(name);
      }
      expect(written, ['A - click (2).wav', 'B - click.wav']);
      expect(File('${dir.path}${Platform.pathSeparator}A - click.wav').readAsStringSync(), 'old');
    });

    test('every song really is rendered with the same options', () async {
      final seen = <String>[];
      // watch what the engine is asked to render for each song
      final sizes = <int>[];
      await exporter.exportMany(
        [song('a', 'A'), song('b', 'B', bars: 8), song('c', 'C', bars: 2)],
        const ExportOptions(format: ExportFormat.flac16, sampleRate: 44100),
        onProgress: (d, t, n) {
          if (n.isNotEmpty) seen.add(n);
          sizes.add(engine.song.length);
        },
      );
      expect(seen, ['A', 'B', 'C']);
      expect(engine.lastExport, (format: AudioFileFormat.flac, bits: 16, sampleRate: 44100, channels: 2));
      final zip = unzip(dest.saved['MetronomeX songs.zip']!);
      expect(zip.files.map((f) => f.name), ['A - click.flac', 'B - click.flac', 'C - click.flac']);
    });

    test('names are made safe and unique', () async {
      final r = await exporter.exportMany(
        [song('a', 'Intro'), song('b', 'intro'), song('c', 'AC/DC: Live?'), song('d', ''), song('e', 'Intro')],
        const ExportOptions(),
      );
      expect(r!.fileNames, ['Intro - click.wav', 'intro - click (2).wav', 'AC_DC_ Live_ - click.wav', 'Untitled - click.wav', 'Intro - click (3).wav']);
      expect(unzip(dest.saved.values.single).files.length, 5);
    });

    test('one song is saved as an ordinary file, not a zip', () async {
      final r = await exporter.exportMany([song('a', 'Solo')], const ExportOptions());
      expect(r!.fileName, 'Solo - click.wav');
      expect(r.count, 1);
      expect(dest.saved.keys, ['Solo - click.wav']);
      expect(dest.lastRequest!.mimeType, 'audio/wav');
    });

    test('songs with no sections are left out and reported', () async {
      final r = await exporter.exportMany(
        [song('a', 'Good'), const Song(id: 'e', name: 'Empty'), song('b', 'Fine')],
        const ExportOptions(),
      );
      expect(r!.count, 2);
      expect(r.skipped, ['Empty']);
      expect(r.fileNames, ['Good - click.wav', 'Fine - click.wav']);
      await expectLater(exporter.exportMany([const Song(id: 'e', name: 'Empty')], const ExportOptions()),
          throwsA(isA<ExportException>()));
      await expectLater(exporter.exportMany([], const ExportOptions()), throwsA(isA<ExportException>()));
    });

    test('audio needs something to include; MIDI does not', () async {
      await expectLater(
          exporter.exportMany([song('a', 'A'), song('b', 'B')],
              const ExportOptions(includeClick: false, includeVoice: false, includeCues: false)),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('Nothing to export'))));
      final r = await exporter.exportMany(
        [song('a', 'A'), song('b', 'B')],
        const ExportOptions(format: ExportFormat.midi, includeClick: false, includeVoice: false, includeCues: false),
      );
      final zip = unzip(dest.saved.values.single);
      expect(zip.files.map((f) => f.name), ['A - click.mid', 'B - click.mid']);
      expect(String.fromCharCodes(zip.files.first.content.sublist(0, 4)), 'MThd', reason: 'a real MIDI file');
      expect(r!.count, 2);
    });

    test('progress is reported before each song, and cancelling stops without saving', () async {
      final log = <String>[];
      var stopAfter = 1;
      final r = await exporter.exportMany(
        [song('a', 'One'), song('b', 'Two'), song('c', 'Three')],
        const ExportOptions(),
        onProgress: (d, t, n) => log.add('$d/$t $n'),
        cancelled: () => log.length > stopAfter,
      );
      expect(r, isNull);
      expect(dest.saved, isEmpty, reason: 'a cancelled export saves nothing');
      expect(log, ['0/3 One', '1/3 Two']);
      expect(tmp.listSync(), isEmpty);

      log.clear();
      stopAfter = 99;
      await exporter.exportMany([song('a', 'One'), song('b', 'Two')], const ExportOptions(),
          onProgress: (d, t, n) => log.add('$d/$t $n'));
      expect(log, ['0/2 One', '1/2 Two', '2/2 ']);
    });

    test('backing out of the save dialog returns null', () async {
      dest.cancel = true;
      expect(await exporter.exportMany([song('a', 'A'), song('b', 'B')], const ExportOptions()), isNull);
      expect(await exporter.exportMany([song('a', 'A')], const ExportOptions()), isNull);
    });

    test('a failed save and a failed render are explained', () async {
      dest.failWith = 'disk full';
      await expectLater(exporter.exportMany([song('a', 'A'), song('b', 'B')], const ExportOptions()),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('Could not save'))));
      dest.failWith = null;
      engine.exportError = 'boom';
      await expectLater(exporter.exportMany([song('a', 'Broken'), song('b', 'B')], const ExportOptions()),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('"Broken"'))));
    });

    test('too much for one file is refused before anything is rendered', () async {
      final huge = [song('a', 'Long', bars: 100), song('b', 'Longer', bars: 100)]
          .map((s) => s.copyWith(sections: [s.sections.first.copyWith(bpmStart: 40, bpmEnd: 40)]))
          .toList();
      final before = engine.startCount;
      await expectLater(
          exporter.exportMany(huge, const ExportOptions(format: ExportFormat.wav32f)),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('too much'))));
      expect(engine.lastExport, isNull, reason: 'nothing was rendered');
      expect(engine.startCount, before);
      // the same songs as FLAC fit
      expect(estimatedBatchBytes(huge, const ExportOptions(format: ExportFormat.flac16)), lessThan(maxBatchBytes));
    });
  });

  group('screen', () {
    final songs = [
      song('a', 'Blue Monk', cue: CueWord.chorus),
      song('b', 'Odd meter drill'),
      const Song(id: 'e', name: 'Empty song'),
      song('c', 'Warm-up ramp'),
    ];

    Future<MemoryDestination> open(
      WidgetTester tester, {
      Size size = const Size(800, 2400),
      String tab = 'Songs',
      bool folderMode = false,
    }) async {
      tester.view.physicalSize = size;
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      final dest = MemoryDestination()..folderMode = folderMode;
      final tmp = Directory.systemTemp.createTempSync('batch_ui');
      addTearDown(() => tmp.deleteSync(recursive: true));
      await tester.pumpWidget(MetronomeApp(
        engine: FakeEngine(),
        library: testLibrary,
        voice: const VoiceLibrary([5, 6, 7, 8]),
        cues: const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]),
        songRepository: MemorySongRepository(songs),
        playlistRepository: MemoryPlaylistRepository([const Playlist(id: 'p', name: 'Gig')]),
        exportDestination: dest,
        exportTempDir: () async => tmp,
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text(tab));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('transfer-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export songs as audio…'));
      await tester.pumpAndSettle();
      return dest;
    }

    testWidgets('the menu opens a page listing every song, all chosen to begin with', (tester) async {
      await open(tester);
      expect(find.text('Export songs'), findsOneWidget);
      for (final id in ['a', 'b', 'c']) {
        expect(tester.widget<CheckboxListTile>(find.byKey(Key('batch-song-$id'))).value, isTrue, reason: id);
      }
      final empty = tester.widget<CheckboxListTile>(find.byKey(const Key('batch-song-e')));
      expect(empty.value, isFalse);
      expect(empty.onChanged, isNull, reason: 'a song without sections cannot be chosen');
      expect(find.text('No sections yet'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('batch-summary'))).data, startsWith('3 songs'));
    });

    testWidgets('choose songs, set the options once, export: one zip named after the songs', (tester) async {
      final dest = await open(tester);
      await tester.tap(find.byKey(const Key('batch-song-b'))); // drop one
      await tester.pump();
      expect(tester.widget<Text>(find.byKey(const Key('batch-summary'))).data, startsWith('2 songs'));

      await tester.tap(find.byKey(const Key('format-wav24')));
      await tester.pump();
      await tester.tap(find.text('Mono'));
      await tester.pump();
      // voice off (default), click on, announcements on
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('inc-voice'))).value, isFalse);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('inc-click'))).value, isTrue);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('inc-cues'))).value, isTrue);

      await tester.tap(find.byKey(const Key('batch-export-button')));
      await tester.pumpAndSettle();
      expect(dest.saved.keys, ['MetronomeX songs.zip']);
      final zip = unzip(dest.saved.values.single);
      expect(zip.files.map((f) => f.name), ['Blue Monk - click.wav', 'Warm-up ramp - click.wav']);
      expect(find.byKey(const Key('batch-done')), findsOneWidget);
      expect(find.textContaining('Saved 2 songs in MetronomeX songs.zip'), findsOneWidget);
    });

    testWidgets('on Windows the page says separate files, and the result names the folder', (tester) async {
      final dest = await open(tester, folderMode: true);
      expect(find.textContaining('separate files in a folder'), findsWidgets);
      expect(find.textContaining('.zip'), findsNothing);
      await tester.tap(find.byKey(const Key('batch-export-button')));
      await tester.pumpAndSettle();
      expect(dest.saved, isEmpty);
      expect(dest.folderSaved.keys, ['Blue Monk - click.wav', 'Odd meter drill - click.wav', 'Warm-up ramp - click.wav']);
      expect(find.byKey(const Key('batch-done')), findsOneWidget);
      expect(find.textContaining('Saved 3 songs as separate files'), findsOneWidget);
      expect(find.text('/saved/folder'), findsOneWidget);
    });

    testWidgets('select none disables Export; select all brings everything back', (tester) async {
      await open(tester);
      final button = find.byKey(const Key('batch-export-button'));
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      expect(find.text('Select none'), findsOneWidget);
      await tester.tap(find.byKey(const Key('batch-select-all')));
      await tester.pump();
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(tester.widget<Text>(find.byKey(const Key('batch-summary'))).data, 'No songs chosen');
      expect(find.text('Select all'), findsOneWidget);
      await tester.tap(find.byKey(const Key('batch-select-all')));
      await tester.pump();
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      expect(tester.widget<Text>(find.byKey(const Key('batch-summary'))).data, startsWith('3 songs'));
    });

    testWidgets('one chosen song is saved as a plain file', (tester) async {
      final dest = await open(tester);
      await tester.tap(find.byKey(const Key('batch-song-a')));
      await tester.tap(find.byKey(const Key('batch-song-c')));
      await tester.pump();
      expect(find.text('saved as one file'), findsOneWidget);
      await tester.tap(find.byKey(const Key('batch-export-button')));
      await tester.pumpAndSettle();
      expect(dest.saved.keys, ['Odd meter drill - click.wav']);
    });

    testWidgets('audio with nothing to include cannot be exported', (tester) async {
      await open(tester);
      await tester.tap(find.byKey(const Key('inc-click')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('inc-cues')));
      await tester.pump();
      expect(find.text('Switch on at least one of these to export audio.'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('batch-export-button'))).onPressed, isNull);
      // MIDI needs none of them
      await tester.tap(find.text('MIDI'));
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byKey(const Key('batch-export-button'))).onPressed, isNotNull);
    });

    testWidgets('a size warning shows when the choice is too big for one file', (tester) async {
      final big = [
        for (var i = 0; i < 3; i++)
          Song(id: 'x$i', name: 'Big $i', sections: [SongSection(bars: 150, bpmStart: 40, bpmEnd: 40)]),
      ];
      tester.view.physicalSize = const Size(800, 2400);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(MetronomeApp(
        engine: FakeEngine(),
        library: testLibrary,
        songRepository: MemorySongRepository(big),
        exportDestination: MemoryDestination(),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Songs'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('transfer-menu')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Export songs as audio…'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('format-wav32f')));
      await tester.pump();
      expect(find.byKey(const Key('batch-too-big')), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('batch-export-button'))).onPressed, isNull);
      await tester.tap(find.text('FLAC'));
      await tester.pump();
      expect(find.byKey(const Key('batch-too-big')), findsNothing);
      expect(tester.widget<FilledButton>(find.byKey(const Key('batch-export-button'))).onPressed, isNotNull);
    });

    testWidgets('the Playlists menu has the same export', (tester) async {
      await open(tester, tab: 'Playlists');
      expect(find.text('Export songs'), findsOneWidget);
      expect(find.byKey(const Key('batch-song-a')), findsOneWidget);
    });

    testWidgets('no overflow on a small phone, and the page scrolls to the bottom', (tester) async {
      await open(tester, size: const Size(360, 640));
      expect(tester.takeException(), isNull);
      await tester.drag(find.byType(Scrollable).hitTestable().first, const Offset(0, -2500));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      expect(find.byKey(const Key('batch-naming-note')), findsOneWidget);
    });
  });
}
