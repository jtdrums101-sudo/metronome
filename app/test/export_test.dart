import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/export/export_destination.dart';
import 'package:metronome_app/export/export_options.dart';
import 'package:metronome_app/export/midi_export.dart';
import 'package:metronome_app/export/song_exporter.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/state/metronome_controller.dart';

import 'controller_test.dart' show testLibrary;
import 'midi_smf.dart';

const midiSong = Song(id: 'm', name: 'Test song', sections: [
  SongSection(name: 'Verse', bars: 2, bpmStart: 120, countInBars: 1),
  SongSection(bars: 1, bpmStart: 120, num: 7, den: 8, groups: [2, 2, 3], cue: CueWord.chorus),
  SongSection(name: 'Build', bars: 2, bpmStart: 80, bpmEnd: 140, subdiv: 3),
]);

void main() {
  group('file names and sizes', () {
    test('sanitizeFileName removes what Windows and Android reject', () {
      expect(sanitizeFileName('My song'), 'My song');
      expect(sanitizeFileName('a/b\\c:d*e?f"g<h>i|j'), 'a_b_c_d_e_f_g_h_i_j');
      expect(sanitizeFileName('  ..hidden.  '), 'hidden');
      expect(sanitizeFileName(''), 'song');
      expect(sanitizeFileName('...'), 'song');
      expect(sanitizeFileName('CON'), '_CON');
      expect(sanitizeFileName('x' * 300).length, 100);
      expect(sanitizeFileName('tab\there'), 'tab_here');
    });

    test('estimated sizes follow the format', () {
      const s = Song(id: 'x', sections: [SongSection(bars: 15, bpmStart: 120)]); // 30 s
      expect(estimatedBytes(s, const ExportOptions()), 30 * 48000 * 2 * 3 + 44, reason: 'WAV 24-bit stereo 48 kHz is the default');
      expect(estimatedBytes(s, const ExportOptions(format: ExportFormat.wav16)), 30 * 48000 * 2 * 2 + 44);
      expect(estimatedBytes(s, const ExportOptions(format: ExportFormat.wav16, mono: true, sampleRate: 44100)), 30 * 44100 * 2 + 44);
      expect(estimatedBytes(s, const ExportOptions(format: ExportFormat.wav24)), 30 * 48000 * 2 * 3 + 44);
      expect(estimatedBytes(s, const ExportOptions(format: ExportFormat.wav32f)), 30 * 48000 * 2 * 4 + 44);
      expect(estimatedBytes(s, const ExportOptions(format: ExportFormat.flac16)), isNull);
      expect(estimatedBytes(s, const ExportOptions(format: ExportFormat.midi)), lessThan(5000));
      expect(formatBytes(900), '900 B');
      expect(formatBytes(2048), '2 KB');
      expect(formatBytes(5 * 1024 * 1024), '5.0 MB');
      expect(formatBytes(250 * 1024 * 1024), '250 MB');
    });

    test('every format has a sensible extension, type and description', () {
      for (final f in ExportFormat.values) {
        expect(f.label, isNotEmpty);
        expect(f.description, isNotEmpty);
        expect(f.mimeType, startsWith('audio/'));
      }
      expect(ExportFormat.flac24.audioFormat, AudioFileFormat.flac);
      expect(ExportFormat.flac24.bits, 24);
      expect(ExportFormat.midi.isAudio, isFalse);
      expect(ExportFormat.midi.extension, 'mid');
      expect(const ExportOptions(includeClick: false).hasSound, isFalse);
      expect(const ExportOptions(includeClick: false, includeCues: true).hasSound, isTrue);
    });
  });

  group('MIDI click track', () {
    final smf = parseSmf(buildMidiClickTrack(midiSong));

    test('is a format-1 file with a conductor track and a click track', () {
      expect(smf.format, 1);
      expect(smf.tracks.length, 2);
      expect(smf.division, 480);
    });

    test('conductor track: name, markers, time signatures and tempi', () {
      expect(smf.meta(0, 0x03).single.text, 'Test song');
      final markers = smf.meta(0, 0x06);
      expect(markers.map((m) => m.text), ['Verse', 'Chorus', 'Build'],
          reason: 'a section without a name uses its voice cue');
      expect(markers[0].tick, 0);
      // section 1: 4 count-in beats + 8 main beats at 480 ticks
      expect(markers[1].tick, 12 * 480);
      final sigs = smf.meta(0, 0x58);
      expect(sigs.map((s) => s.payload), [
        [4, 2, 24, 8], // 4/4
        [7, 3, 12, 8], // 7/8 (an eighth-note beat)
        [4, 2, 24, 8],
      ]);
      final tempos = smf.meta(0, 0x51);
      expect(tempos.first.tick, 0);
      expect(tempos.first.tempoMicros, 500000, reason: '120 BPM = 0.5 s per quarter');
      // 7/8 at "120" counts eighths: 60 quarters/min = 1,000,000 us per quarter
      expect(tempos.firstWhere((t) => t.tick == markers[1].tick).tempoMicros, 1000000);
      // the gradual tempo change writes a tempo on (nearly) every beat
      final ramp = tempos.where((t) => t.tick >= markers[2].tick).toList();
      expect(ramp.length, 8, reason: '2 bars x 4 beats = 8 beats, each at its own tempo');
      for (var i = 1; i < ramp.length; i++) {
        expect(ramp[i].tempoMicros, lessThan(ramp[i - 1].tempoMicros), reason: 'speeding up');
      }
    });

    test('click track: count-in, accents, group accents, subdivisions', () {
      final on = smf.tracks[1].where((e) => e.isNoteOn).toList();
      expect(on.every((e) => e.channel == 9), isTrue, reason: 'MIDI channel 10');
      // count-in: cowbell, accent louder than the rest
      expect(on.take(4).map((e) => e.note), everyElement(midiCountInNote));
      expect(on.take(4).map((e) => e.velocity), [127, 95, 95, 95]);
      expect(on.take(4).map((e) => e.tick), [0, 480, 960, 1440]);
      // main beats: first of the bar is the accent note, the others the beat note
      expect(on[4].note, midiAccentNote);
      expect(on[4].tick, 4 * 480);
      expect(on[5].note, midiBeatNote);
      expect(on[8].note, midiAccentNote, reason: 'bar 2 beat 1');
      // 7/8 grouped 2+2+3: accents on beats 1, 3 and 5 (softer on 3 and 5)
      final seven = on.where((e) => e.tick >= 12 * 480 && e.tick < 12 * 480 + 7 * 240).toList();
      expect(seven.length, 7);
      expect(seven.map((e) => e.note), [76, 77, 76, 77, 76, 77, 77]);
      expect(seven.map((e) => e.velocity), [127, 100, 100, 100, 100, 100, 100].asMap().entries
          .map((e) => e.key == 0 ? 127 : 100));
      expect(seven.map((e) => e.tick - 12 * 480), [0, 240, 480, 720, 960, 1200, 1440]);
      // subdivision 3 in the last section: two extra claves notes per beat
      final buildStart = 12 * 480 + 7 * 240;
      final build = on.where((e) => e.tick >= buildStart).toList();
      expect(build.length, 8 * 3);
      expect(build.where((e) => e.note == midiSubNote).length, 16);
      expect(build.take(3).map((e) => e.tick - buildStart), [0, 160, 320]);
    });

    test('every note-on has a later note-off and the track is well formed', () {
      final events = smf.tracks[1];
      final offs = events.where((e) => e.isNoteOff).length;
      expect(offs, events.where((e) => e.isNoteOn).length);
      var last = 0;
      for (final e in events) {
        expect(e.tick, greaterThanOrEqualTo(last));
        last = e.tick;
      }
      expect(events.last.isMeta && events.last.metaType == 0x2F, isTrue);
      expect(smf.tracks[0].last.metaType, 0x2F);
    });

    test('the tempo map adds up to the duration the app shows for the song', () {
      final seconds = smf.secondsAt(smf.endTick);
      expect(seconds, closeTo(midiSong.duration.inMilliseconds / 1000, 0.003));
    });

    test('a steady song is exactly its length', () {
      const s = Song(id: 's', sections: [SongSection(bars: 8, bpmStart: 100, num: 3)]);
      final m = parseSmf(buildMidiClickTrack(s));
      expect(m.secondsAt(m.endTick), closeTo(8 * 3 * 0.6, 1e-3));
      expect(m.meta(0, 0x51).length, 1, reason: 'one tempo for a steady song');
    });

    test('an empty song still produces a valid file', () {
      final m = parseSmf(buildMidiClickTrack(const Song(id: 'e', name: '')));
      expect(m.tracks.length, 2);
      expect(m.meta(0, 0x03).single.text, 'Click');
    });
  });

  group('SongExporter', () {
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
      tmp = Directory.systemTemp.createTempSync('export_test');
      exporter = SongExporter(controller: c, destination: dest, tempDir: () async => tmp);
    });
    tearDown(() {
      c.dispose();
      tmp.deleteSync(recursive: true);
    });

    test('renders audio with the chosen options and hands the bytes to the save dialog', () async {
      final r = await exporter.export(
          midiSong, const ExportOptions(format: ExportFormat.flac24, sampleRate: 44100, mono: true));
      expect(r, isNotNull);
      expect(r!.fileName, 'Test song - click.flac');
      expect(r.savedTo, '/saved/Test song - click.flac');
      expect(dest.saved['Test song - click.flac']!.length, 1000, reason: 'the bytes the engine wrote');
      expect(dest.lastRequest!.mimeType, 'audio/flac');
      expect(engine.lastExport,
          (format: AudioFileFormat.flac, bits: 24, sampleRate: 44100, channels: 1));
      expect(tmp.listSync(), isEmpty, reason: 'temporary render is deleted');
    });

    test('the song, not the live metronome, is what gets rendered - then everything is put back', () async {
      c.setBpm(77);
      c.setVoiceEnabled(true);
      c.setClickMuted(true);
      await exporter.export(
          midiSong, const ExportOptions(includeClick: true, includeVoice: false, includeCues: true));
      // during the render the export settings were used; afterwards the live ones are back
      expect(engine.song.length, 1, reason: 'live metronome restored');
      expect(engine.song.single.bpmStart, 77);
      expect(engine.voiceEnabled, isTrue);
      expect(engine.voiceMuteClick, isTrue);
      expect(engine.cuesEnabled, isTrue);
    });

    test('export settings reach the engine while rendering', () async {
      bool? voiceDuring, muteDuring, cuesDuring;
      int sections = 0;
      final spy = _SpyEngine((e) {
        voiceDuring = e.voiceEnabled;
        muteDuring = e.voiceMuteClick;
        cuesDuring = e.cuesEnabled;
        sections = e.song.length;
      });
      final cc = MetronomeController(spy, testLibrary,
          voice: const VoiceLibrary([1, 2, 3, 4]), cues: const CueLibrary([1, 2, 3, 4, 5, 6, 7, 8, 9, 10]));
      addTearDown(cc.dispose);
      final ex = SongExporter(controller: cc, destination: dest, tempDir: () async => tmp);
      await ex.export(midiSong,
          const ExportOptions(includeClick: false, includeVoice: true, includeCues: false));
      expect(voiceDuring, isTrue);
      expect(muteDuring, isTrue, reason: 'click switched off');
      expect(cuesDuring, isFalse);
      expect(sections, 3);
    });

    test('playback is stopped first', () async {
      c.play();
      await exporter.export(midiSong, const ExportOptions());
      expect(c.playing, isFalse);
    });

    test('MIDI needs no engine', () async {
      final r = await exporter.export(midiSong, const ExportOptions(format: ExportFormat.midi));
      expect(r!.fileName, 'Test song - click.mid');
      expect(engine.lastExport, isNull);
      expect(parseSmf(dest.saved['Test song - click.mid']!).tracks.length, 2);
    });

    test('cancelling the save dialog returns null and saves nothing', () async {
      dest.cancel = true;
      expect(await exporter.export(midiSong, const ExportOptions()), isNull);
      expect(dest.saved, isEmpty);
    });

    test('the default file name is "<song name> - click" with the format\'s extension', () async {
      await exporter.export(midiSong, const ExportOptions(format: ExportFormat.wav16));
      expect(dest.saved.keys.single, 'Test song - click.wav');
      expect(clickStem('Intro'), 'Intro - click');
      expect(clickStem('AC/DC: Live?'), 'AC_DC_ Live_ - click');
      expect(clickStem(''), 'Untitled - click');
    });

    test('a custom file name is cleaned up', () async {
      await exporter.export(midiSong, const ExportOptions(format: ExportFormat.midi), fileStem: 'a/b:c');
      expect(dest.saved.keys.single, 'a_b_c.mid');
    });

    test('problems become readable errors', () async {
      await expectLater(exporter.export(const Song(id: 'e'), const ExportOptions()),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('section'))));
      await expectLater(
          exporter.export(midiSong, const ExportOptions(includeClick: false)),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('Nothing to export'))));
      dest.failWith = 'disk full';
      await expectLater(exporter.export(midiSong, const ExportOptions()),
          throwsA(isA<ExportException>().having((e) => e.message, 'message', contains('disk full'))));
      dest.failWith = null;
      engine.exportError = 'Endless songs cannot be exported';
      await expectLater(exporter.export(midiSong, const ExportOptions()),
          throwsA(isA<EngineException>()));
      expect(engine.song.length, 1, reason: 'live metronome restored even when the render fails');
      expect(tmp.listSync(), isEmpty);
    });
  });
}

class _SpyEngine extends FakeEngine {
  _SpyEngine(this.onExport);
  final void Function(FakeEngine) onExport;
  @override
  int exportAudio(String path,
      {required AudioFileFormat format, required int bits, int sampleRate = 48000, int channels = 2}) {
    onExport(this);
    return super.exportAudio(path, format: format, bits: bits, sampleRate: sampleRate, channels: channels);
  }
}
