import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/export/export_destination.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;
import 'midi_smf.dart';

const two = Song(id: 's1', name: 'Two parts', sections: [
  SongSection(name: 'Verse', bars: 8, bpmStart: 100),
  SongSection(name: 'Chorus', bars: 4, bpmStart: 120, countInBars: 1, cue: CueWord.chorus),
]);

class Rig {
  Rig(this.engine, this.dest, this.tmp);
  final FakeEngine engine;
  final MemoryDestination dest;
  final Directory tmp;
}

Future<Rig> open(
  WidgetTester tester, {
  Song song = two,
  Size size = const Size(800, 2600),
  bool voices = true,
  bool viaList = false,
}) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  final engine = FakeEngine();
  final dest = MemoryDestination();
  final tmp = Directory.systemTemp.createTempSync('export_ui');
  addTearDown(() => tmp.deleteSync(recursive: true));
  await tester.pumpWidget(MetronomeApp(
    engine: engine,
    library: testLibrary,
    voice: voices ? const VoiceLibrary([5, 6, 7, 8]) : const VoiceLibrary([]),
    cues: voices ? const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]) : const CueLibrary([]),
    songRepository: MemorySongRepository([song]),
    exportDestination: dest,
    exportTempDir: () async => tmp,
  ));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Songs'));
  await tester.pumpAndSettle();
  if (viaList) {
    await tester.tap(find.byTooltip('More'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Export audio…'));
  } else {
    await tester.tap(find.text(song.name));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('export-song')));
  }
  await tester.pumpAndSettle();
  return Rig(engine, dest, tmp);
}

Future<void> runExport(WidgetTester tester) async {
  final b = find.byKey(const Key('export-button'));
  await tester.ensureVisible(b);
  await tester.tap(b);
  await tester.pump(const Duration(milliseconds: 100)); // the short pause before rendering
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('opens from the song editor and exports 24-bit stereo 48 kHz WAV by default', (tester) async {
    final r = await open(tester);
    expect(find.text('Export'), findsWidgets);
    for (final f in ['WAV', 'FLAC', 'MIDI']) {
      expect(find.text(f), findsOneWidget, reason: '$f button');
    }
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('format-wav24'))).selected, isTrue);
    expect(find.byKey(const Key('format-flac16')), findsNothing, reason: 'bit depths of the chosen family only');
    await runExport(tester);
    expect(r.engine.lastExport, (format: AudioFileFormat.wav, bits: 24, sampleRate: 48000, channels: 2));
    expect(r.dest.saved.keys.single, 'Two parts - click.wav');
    expect(find.byKey(const Key('export-done')), findsOneWidget);
    expect(find.textContaining('Saved Two parts - click.wav'), findsOneWidget);
    expect(find.text('/saved/Two parts - click.wav'), findsOneWidget);
    expect(r.tmp.listSync(), isEmpty);
  });

  testWidgets('Export stays in view at the bottom, even on a short phone', (tester) async {
    await open(tester, size: const Size(360, 640));
    final r = tester.getRect(find.byKey(const Key('export-button')));
    expect(r.bottom, lessThanOrEqualTo(640));
    expect(r.top, greaterThan(640 - 100), reason: 'sits in the bottom bar');
    // and it is still there after scrolling the options
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(tester.getRect(find.byKey(const Key('export-button'))).bottom, lessThanOrEqualTo(640));
  });

  testWidgets('switching WAV to FLAC keeps the bit depth when it exists', (tester) async {
    final r = await open(tester);
    await tester.tap(find.byKey(const Key('format-wav24')));
    await tester.pump();
    await tester.tap(find.text('FLAC'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('format-flac24'))).selected, isTrue);
    await tester.tap(find.text('WAV'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('format-wav24'))).selected, isTrue);
    // 32-bit float exists only for WAV: FLAC falls back to 16-bit
    await tester.tap(find.byKey(const Key('format-wav32f')));
    await tester.pump();
    await tester.tap(find.text('FLAC'));
    await tester.pump();
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('format-flac16'))).selected, isTrue);
    await runExport(tester);
    expect(r.engine.lastExport!.bits, 16);
  });

  testWidgets('also opens from the song list menu', (tester) async {
    await open(tester, viaList: true);
    expect(find.byKey(const Key('export-button')), findsOneWidget);
    expect(find.text('Two parts'), findsWidgets);
  });

  testWidgets('FLAC 24-bit, 44.1 kHz, mono is what the engine is asked for', (tester) async {
    final r = await open(tester);
    await tester.tap(find.text('FLAC'));
    await tester.pump();
    expect(find.byKey(const Key('format-wav24')), findsNothing);
    expect(tester.widget<ChoiceChip>(find.byKey(const Key('format-flac24'))).selected, isTrue, reason: 'WAV 24-bit became FLAC 24-bit');
    await tester.tap(find.byKey(const Key('format-flac24')));
    await tester.pump();
    await tester.tap(find.text('44.1 kHz'));
    await tester.pump();
    await tester.tap(find.text('Mono'));
    await tester.pump();
    expect(find.text('.flac'), findsOneWidget, reason: 'the extension follows the format');
    await runExport(tester);
    expect(r.engine.lastExport, (format: AudioFileFormat.flac, bits: 24, sampleRate: 44100, channels: 1));
    expect(r.dest.saved.keys.single, 'Two parts - click.flac');
    expect(r.dest.lastRequest!.mimeType, 'audio/flac');
  });

  testWidgets('a typed file name is used, and unsafe characters are replaced', (tester) async {
    final r = await open(tester);
    await tester.enterText(find.byKey(const Key('file-name')), 'Gig 3: set/2');
    await tester.pump();
    await runExport(tester);
    expect(r.dest.saved.keys.single, 'Gig 3_ set_2.wav');
  });

  testWidgets('MIDI hides the audio options and writes a valid file', (tester) async {
    final r = await open(tester);
    expect(find.byKey(const Key('rate')), findsOneWidget);
    await tester.tap(find.text('MIDI'));
    await tester.pump();
    expect(find.byKey(const Key('rate')), findsNothing);
    expect(find.byKey(const Key('inc-click')), findsNothing);
    expect(find.byKey(const Key('midi-note')), findsOneWidget);
    expect(find.textContaining('needs an instrument'), findsOneWidget);
    expect(find.textContaining('MIDI channel 10'), findsOneWidget);
    await runExport(tester);
    expect(r.engine.lastExport, isNull, reason: 'no audio render for MIDI');
    final smf = parseSmf(r.dest.saved['Two parts - click.mid']!);
    expect(smf.meta(0, 0x06).map((m) => m.text), ['Verse', 'Chorus']);
  });

  testWidgets('Drums switch: off and unavailable without grooves', (tester) async {
    await open(tester);
    final sw = tester.widget<SwitchListTile>(find.byKey(const Key('inc-drums')));
    expect(sw.onChanged, isNull);
    expect(sw.value, isFalse);
    expect(find.text('No drum grooves in this song yet'), findsOneWidget);
  });

  testWidgets('Drums switch: a song with grooves exports with the drums mixed in', (tester) async {
    const withDrums = Song(id: 's1', name: 'Two parts', sections: [
      SongSection(name: 'Verse', bars: 8, bpmStart: 100, groove: 'rock-basic'),
    ]);
    final r = await open(tester, song: withDrums);
    final sw = tester.widget<SwitchListTile>(find.byKey(const Key('inc-drums')));
    expect(sw.value, isTrue, reason: 'on by default when the song has drums');
    await runExport(tester);
    expect(r.dest.saved, isNotEmpty);
    // (the engine side of the drums flag is covered in drums_test.dart)
    await tester.ensureVisible(find.byKey(const Key('inc-drums')));
    await tester.tap(find.byKey(const Key('inc-drums')));
    await tester.pump();
    expect(tester.widget<SwitchListTile>(find.byKey(const Key('inc-drums'))).value, isFalse);
  });

  testWidgets('include switches: click off alone disables Export, cues-only is allowed', (tester) async {
    final r = await open(tester);
    await tester.tap(find.byKey(const Key('inc-click')));
    await tester.pump();
    expect(find.text('Switch on at least one of these to export audio.'), findsNothing,
        reason: 'announcements are on by default for a song with cues');
    await tester.ensureVisible(find.byKey(const Key('inc-cues')));
    await tester.tap(find.byKey(const Key('inc-cues')));
    await tester.pump();
    expect(find.text('Switch on at least one of these to export audio.'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('export-button'))).onPressed, isNull);
    await tester.tap(find.byKey(const Key('inc-cues')));
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('export-button'))).onPressed, isNotNull);
    await runExport(tester);
    expect(r.dest.saved, isNotEmpty);
  });

  testWidgets('announcements switch is disabled when the song has no cues', (tester) async {
    await open(tester, song: const Song(id: 'n', name: 'No cues', sections: [SongSection(bars: 4)]));
    expect(find.text('No section in this song has a voice cue yet'), findsOneWidget);
    final tile = tester.widget<SwitchListTile>(find.byKey(const Key('inc-cues')));
    expect(tile.onChanged, isNull);
    expect(tile.value, isFalse);
  });

  testWidgets('voice options are not offered when there are no voice recordings', (tester) async {
    await open(tester, voices: false);
    expect(find.byKey(const Key('inc-voice')), findsNothing);
    expect(find.byKey(const Key('inc-cues')), findsNothing);
    expect(find.byKey(const Key('inc-click')), findsOneWidget);
  });

  testWidgets('cancelling the save dialog shows neither success nor error', (tester) async {
    final r = await open(tester);
    r.dest.cancel = true;
    await runExport(tester);
    expect(find.byKey(const Key('export-done')), findsNothing);
    expect(find.byKey(const Key('export-error')), findsNothing);
    expect(find.text('Export'), findsWidgets, reason: 'button is usable again');
  });

  testWidgets('errors are shown on the page', (tester) async {
    final r = await open(tester);
    r.engine.exportError = 'Could not write the file';
    await runExport(tester);
    expect(find.byKey(const Key('export-error')), findsOneWidget);
    expect(find.text('Could not write the file'), findsOneWidget);
    r.engine.exportError = null;
    r.dest.failWith = 'disk full';
    await runExport(tester);
    expect(find.textContaining('disk full'), findsOneWidget);
    r.dest.failWith = null;
    await runExport(tester);
    expect(find.byKey(const Key('export-error')), findsNothing, reason: 'cleared by a successful export');
    expect(find.byKey(const Key('export-done')), findsOneWidget);
  });

  testWidgets('changing an option clears the previous result', (tester) async {
    await open(tester);
    await runExport(tester);
    expect(find.byKey(const Key('export-done')), findsOneWidget);
    await tester.tap(find.byKey(const Key('format-wav24')));
    await tester.pump();
    expect(find.byKey(const Key('export-done')), findsNothing);
  });

  testWidgets('size estimate, and a warning for very large files', (tester) async {
    await open(tester, song: const Song(id: 'big', name: 'Marathon', sections: [
      SongSection(bars: 600, bpmStart: 60), // 40 minutes
    ]));
    expect(find.byKey(const Key('size-warning')), findsOneWidget);
    Text est() => tester.widget<Text>(find.byKey(const Key('size-estimate')));
    expect(est().data, contains('40:00'));
    expect(est().data, contains('MB'));
    await tester.tap(find.text('FLAC'));
    await tester.pump();
    expect(find.byKey(const Key('size-warning')), findsNothing);
    expect(est().data, contains('about a tenth of WAV'));
    await tester.tap(find.text('MIDI'));
    await tester.pump();
    expect(est().data, contains('KB'));
    expect(find.byKey(const Key('size-warning')), findsNothing);
  });

  testWidgets('the export page fits a small phone (360x640), all the way down', (tester) async {
    await open(tester, size: const Size(360, 640));
    expect(tester.takeException(), isNull, reason: 'top');
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull, reason: 'bottom');
    await runExport(tester);
    expect(tester.takeException(), isNull, reason: 'after exporting');
  });
}
