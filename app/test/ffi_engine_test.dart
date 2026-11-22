// Integration test against the REAL C++ core. Needs the built library:
//   (cd ../core && ./build.sh)   then   flutter test
// Set METRO_CORE_LIB to override the library path.
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/ffi_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/export/midi_export.dart';
import 'package:metronome_app/songs/song.dart';

import 'midi_smf.dart';

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

void main() {
  final lib = _libPath();
  final skip = lib == null ? 'core library not built (run core/build.sh)' : false;

  group('FfiEngine against the real core', () {
    late FfiEngine e;
    setUp(() => e = FfiEngine(openAudio: false, libraryPath: lib));
    tearDown(() => e.dispose());

    test('starting at a section and jumping reach the real core', () {
      e.setSong([
        const Section(bars: 2, bpmStart: 120),
        const Section(bars: 2, bpmStart: 60),
      ]);
      e.startAt(1);
      expect(e.isRunning, isTrue);
      e.jumpTo(0);
      e.stop();
      e.start();
      e.jumpTo(1);
      e.stop();
      expect(e.isRunning, isFalse);
    });

    test('exposes the built-in sounds', () {
      expect(e.soundNames.length, greaterThanOrEqualTo(5));
      expect(e.soundNames.first.toLowerCase(), contains('woodblock'));
    });

    test('exports a WAV whose length matches the song exactly', () {
      // 1 bar count-in + 2 bars of 3/4 at 90 bpm, 48 kHz = 9 beats * 32000 frames
      e.setSong(const [
        Section(bars: 2, bpmStart: 90, num: 3, den: 4, countInBars: 1),
      ]);
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final path = '${dir.path}/song.wav';
      final frames = e.exportWav(path, bits: 24);
      expect(frames, 9 * 32000);
      final f = File(path);
      expect(f.lengthSync(), 44 + frames * 2 * 3);
      final head = f.readAsBytesSync().sublist(0, 12);
      expect(String.fromCharCodes(head.sublist(0, 4)), 'RIFF');
      expect(String.fromCharCodes(head.sublist(8, 12)), 'WAVE');
    });

    test('struct layout: odd-meter grouping and tempo ramp survive the FFI boundary', () {
      e.setSong(const [
        Section(bars: 1, bpmStart: 120, num: 7, den: 8, groups: [2, 2, 3]),
        Section(bars: 2, bpmStart: 60, bpmEnd: 120, num: 4, den: 4, subdiv: 2),
      ]);
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final frames = e.exportWav('${dir.path}/a.wav');
      // section 1: 7 beats @ 120 bpm, 48 kHz -> 24000 frames per beat
      final s1 = 7 * 24000;
      // section 2: 8 beats ramping 60..120 bpm, beat j lasts 60/(60+60*j/8) s
      var s2 = 0.0;
      for (var j = 0; j < 8; j++) {
        s2 += 60 / (60 + 60 * j / 8) * 48000;
      }
      expect((frames - (s1 + s2)).abs(), lessThan(3));
    });

    test('decay really shortens a recorded woodblock (real samples, real engine)', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final lib = await SoundLibrary.load(e);
      final wb = lib.bySlug('woodblock-classic')!.engineId;
      // one 4/4 bar at 40 bpm: first beat at 0, next one 1.5 s later
      e.setSong(const [Section(bars: 1, bpmStart: 40, num: 4, den: 4)]);
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));

      List<double> render(double decayMs) {
        for (final r in SoundRole.values) {
          e.setRole(r, RoleSettings(soundId: wb, decayMs: decayMs));
        }
        final path = '${dir.path}/d${decayMs.round()}.wav';
        e.exportWav(path);
        final b = File(path).readAsBytesSync();
        final bd = ByteData.sublistView(b);
        final frames = (b.length - 44) ~/ 4;
        return [for (var i = 0; i < frames; i++) bd.getInt16(44 + i * 4, Endian.little) / 32768.0];
      }

      double energy(List<double> x, int fromMs, int toMs) {
        var acc = 0.0;
        for (var i = fromMs * 48; i < toMs * 48; i++) {
          acc += x[i] * x[i];
        }
        return acc;
      }

      final natural = render(0);
      final tight = render(60);
      expect(energy(natural, 0, 30), greaterThan(0.01), reason: 'the hit is audible');
      // the attack is untouched, the ring (120-300 ms) is strongly damped
      expect(energy(tight, 0, 5) / energy(natural, 0, 5), greaterThan(0.7));
      expect(energy(natural, 120, 300), greaterThan(1e-5), reason: 'natural sound rings');
      expect(energy(tight, 120, 300) / energy(natural, 120, 300), lessThan(0.01));
    });

    test('voice counting is audible in an export; muting the click leaves only the voice', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final lib = await SoundLibrary.load(e);
      final voice = await VoiceLibrary.load(e);
      expect(voice.available, isTrue);
      final wb = lib.bySlug('woodblock-classic')!.engineId;
      for (final r in SoundRole.values) {
        e.setRole(r, RoleSettings(soundId: wb));
      }
      // 4/4 at 60 bpm: beats at 0, 1, 2, 3 s (48 kHz)
      e.setSong(const [Section(bars: 1, bpmStart: 60, num: 4, den: 4)]);
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));

      List<double> render(String name, {required bool voiceOn, bool muteClick = false}) {
        e.setVoice(
            enabled: voiceOn, gain: 1.0, muteClick: muteClick, wordIds: voice.wordSoundIds);
        final path = '${dir.path}/$name.wav';
        e.exportWav(path);
        final b = File(path).readAsBytesSync();
        final bd = ByteData.sublistView(b);
        final frames = (b.length - 44) ~/ 4;
        return [for (var i = 0; i < frames; i++) bd.getInt16(44 + i * 4, Endian.little) / 32768.0];
      }

      double energy(List<double> x, int fromMs, int toMs) {
        var acc = 0.0;
        for (var i = fromMs * 48; i < toMs * 48 && i < x.length; i++) {
          acc += x[i] * x[i];
        }
        return acc;
      }

      final clickOnly = render('click', voiceOn: false);
      final both = render('both', voiceOn: true);
      final voiceOnly = render('voice', voiceOn: true, muteClick: true);

      // 120-330 ms after a beat the click has died away but the spoken word is still going
      for (final beatMs in [1000, 2000, 3000]) {
        final from = beatMs + 150, to = beatMs + 330;
        expect(energy(clickOnly, from, to), lessThan(0.5), reason: 'click has faded');
        expect(energy(both, from, to), greaterThan(energy(clickOnly, from, to) + 1.0),
            reason: 'a word is spoken on beat at ${beatMs}ms');
      }
      // voice only: the click's sharp attack is gone, speech is not
      expect(energy(voiceOnly, 1000, 1330), greaterThan(1.0));
      expect(energy(voiceOnly, 1000, 1330), lessThan(energy(both, 1000, 1330)));
    });

    test('the duration shown for a song matches the audio the engine exports', () {
      const song = Song(id: 't', loop: false, sections: [
        SongSection(bars: 3, bpmStart: 100, countInBars: 2),
        SongSection(bars: 2, bpmStart: 120, num: 7, den: 8, groups: [2, 2, 3], countInBars: 1),
        SongSection(bars: 4, bpmStart: 80, bpmEnd: 150, subdiv: 3),
        SongSection(bars: 1, bpmStart: 60, num: 3),
      ]);
      e.setSong(song.toEngineSections());
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final frames = e.exportWav('${dir.path}/song.wav');
      final seconds = frames / 48000;
      final estimate = song.duration.inMilliseconds / 1000;
      expect(seconds, closeTo(estimate, 0.005));
    });

    test('a section cue is spoken in the last bar before the section (real voice, real engine)', () async {
      TestWidgetsFlutterBinding.ensureInitialized();
      final lib = await SoundLibrary.load(e);
      final cues = await CueLibrary.load(e);
      expect(cues.available, isTrue);
      final wb = lib.bySlug('woodblock-classic')!.engineId;
      for (final r in SoundRole.values) {
        e.setRole(r, RoleSettings(soundId: wb, gain: 0));
      }
      // clicks muted: any energy comes from the spoken cue. 60 bpm, 4/4: beats at 0,1,2,...
      // section 1 = bars 0..1 (beats 0-7), section 2 (Chorus) starts at beat 8.
      e.setSong(const [
        SongSection(bars: 2, bpmStart: 60),
        SongSection(bars: 2, bpmStart: 60, cue: CueWord.chorus),
      ].map((s) => s.toEngine()).toList());
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));

      List<double> render(String name, bool on) {
        e.setCues(enabled: on, gain: 1.0, wordIds: cues.wordSoundIds);
        final path = '${dir.path}/$name.wav';
        e.exportWav(path);
        final b = File(path).readAsBytesSync();
        final bd = ByteData.sublistView(b);
        final frames = (b.length - 44) ~/ 4;
        return [for (var i = 0; i < frames; i++) bd.getInt16(44 + i * 4, Endian.little) / 32768.0];
      }

      double energy(List<double> x, double fromSec, double toSec) {
        var acc = 0.0;
        for (var i = (fromSec * 48000).round(); i < (toSec * 48000).round() && i < x.length; i++) {
          acc += x[i] * x[i];
        }
        return acc;
      }

      final on = render('on', true);
      final off = render('off', false);
      // announced at beat 6 (6.0 s) = two beats before the section; "Chorus" lasts ~0.7 s
      expect(energy(off, 0, 14), lessThan(1e-9), reason: 'clicks are muted');
      expect(energy(on, 6.0, 6.8), greaterThan(1.0), reason: 'the word is spoken');
      expect(energy(on, 0, 5.9), lessThan(1e-9), reason: 'nothing before it');
      expect(energy(on, 7.2, 14), lessThan(1e-9), reason: 'nothing after it');
    });

    test('export formats: sizes, FLAC contents, mono and 44.1 kHz (real engine)', () async {
      // 1 bar count-in + 2 bars of 4/4 at 120 bpm = 6.000 s
      e.setSong(const [SongSection(bars: 2, bpmStart: 120, countInBars: 1)].map((s) => s.toEngine()).toList());
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      int export(String name, AudioFileFormat fmt, int bits, {int rate = 48000, int ch = 2}) =>
          e.exportAudio('${dir.path}/$name', format: fmt, bits: bits, sampleRate: rate, channels: ch);

      expect(export('a.wav', AudioFileFormat.wav, 16), 6 * 48000);
      expect(File('${dir.path}/a.wav').lengthSync(), 44 + 6 * 48000 * 4);
      expect(export('b.wav', AudioFileFormat.wav, 16, rate: 44100, ch: 1), 6 * 44100);
      expect(File('${dir.path}/b.wav').lengthSync(), 44 + 6 * 44100 * 2);
      expect(export('c.wav', AudioFileFormat.wav, 24), 6 * 48000);
      expect(File('${dir.path}/c.wav').lengthSync(), 44 + 6 * 48000 * 6);
      expect(export('d.wav', AudioFileFormat.wav, 32), 6 * 48000);
      expect(File('${dir.path}/d.wav').lengthSync(), 44 + 6 * 48000 * 8);

      expect(export('e.flac', AudioFileFormat.flac, 16), 6 * 48000);
      final flac = File('${dir.path}/e.flac');
      expect(String.fromCharCodes(flac.readAsBytesSync().sublist(0, 4)), 'fLaC');
      expect(flac.lengthSync(), lessThan(File('${dir.path}/a.wav').lengthSync() ~/ 4));
      expect(export('f.flac', AudioFileFormat.flac, 24, ch: 1), 6 * 48000);

      expect(() => export('x.flac', AudioFileFormat.flac, 32), throwsA(isA<EngineException>()));
      expect(() => export('x.wav', AudioFileFormat.wav, 16, rate: 100), throwsA(isA<EngineException>()));

      // macOS only: decode our FLAC with Apple's own decoder; it must match the WAV bit for bit
      if (Platform.isMacOS && File('/usr/bin/afconvert').existsSync()) {
        final r = Process.runSync('/usr/bin/afconvert',
            ['-f', 'WAVE', '-d', 'LEI16', flac.path, '${dir.path}/e_back.wav']);
        expect(r.exitCode, 0);
        Uint8List data(String p) {
          final b = File(p).readAsBytesSync();
          final bd = ByteData.sublistView(b);
          var pos = 12;
          while (pos + 8 <= b.length) {
            final id = String.fromCharCodes(b.sublist(pos, pos + 4));
            final n = bd.getUint32(pos + 4, Endian.little);
            if (id == 'data') return b.sublist(pos + 8, pos + 8 + n);
            pos += 8 + n + (n & 1);
          }
          return Uint8List(0);
        }

        final original = data('${dir.path}/a.wav');
        final decoded = data('${dir.path}/e_back.wav');
        expect(decoded.length, original.length);
        expect(decoded, original, reason: 'FLAC decodes to exactly the WAV samples');
      }
    });

    test('the MIDI tempo map and the engine agree on how long a song is', () {
      const song = Song(id: 't', sections: [
        SongSection(bars: 3, bpmStart: 100, countInBars: 2),
        SongSection(bars: 2, bpmStart: 120, num: 7, den: 8, groups: [2, 2, 3], countInBars: 1),
        SongSection(bars: 4, bpmStart: 80, bpmEnd: 150, subdiv: 3),
        SongSection(bars: 1, bpmStart: 60, num: 3),
      ]);
      e.setSong(song.toEngineSections());
      final dir = Directory.systemTemp.createTempSync('metro_test');
      addTearDown(() => dir.deleteSync(recursive: true));
      final frames = e.exportAudio('${dir.path}/s.wav', format: AudioFileFormat.wav, bits: 16);
      final midi = parseSmf(buildMidiClickTrack(song));
      expect(midi.secondsAt(midi.endTick), closeTo(frames / 48000, 0.004));
    });

    test('endless songs cannot be exported', () {
      e.setSong(const [Section(bars: 0, bpmStart: 120)]);
      expect(() => e.exportWav('/tmp/never.wav'), throwsA(isA<EngineException>()));
    });

    test('role settings are accepted, invalid sound ids rejected', () {
      e.setRole(SoundRole.beat, const RoleSettings(soundId: 1, semitones: 7, decayMs: 40));
      expect(() => e.setRole(SoundRole.beat, const RoleSettings(soundId: 99)),
          throwsA(isA<EngineException>()));
    });

    test('start/stop and position', () {
      e.setSong(const [Section(bars: 0, bpmStart: 120)]);
      expect(e.isRunning, isFalse);
      e.start();
      expect(e.isRunning, isTrue);
      e.stop();
      expect(e.isRunning, isFalse);
      expect(e.position().finished, isFalse);
    });
  }, skip: skip);
}
