import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/state/decay_scale.dart';

Uint8List wav16({
  required int channels,
  required List<int> samples,
  int rate = 44100,
}) {
  final data = ByteData(samples.length * 2);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(i * 2, samples[i], Endian.little);
  }
  final b = BytesBuilder();
  void tag(String t) => b.add(t.codeUnits);
  void u32(int v) =>
      b.add((ByteData(4)..setUint32(0, v, Endian.little)).buffer.asUint8List());
  void u16(int v) =>
      b.add((ByteData(2)..setUint16(0, v, Endian.little)).buffer.asUint8List());
  tag('RIFF');
  u32(36 + data.lengthInBytes);
  tag('WAVE');
  tag('fmt ');
  u32(16);
  u16(1);
  u16(channels);
  u32(rate);
  u32(rate * channels * 2);
  u16(channels * 2);
  u16(16);
  tag('data');
  u32(data.lengthInBytes);
  b.add(data.buffer.asUint8List());
  return b.toBytes();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('decodeWav', () {
    test('reads mono 16-bit', () {
      final w = decodeWav(
        wav16(channels: 1, samples: [0, 16384, -16384, 32767]),
      );
      expect(w.sampleRate, 44100);
      expect(w.samples.length, 4);
      expect(w.samples[1], closeTo(0.5, 1e-4));
      expect(w.samples[2], closeTo(-0.5, 1e-4));
    });

    test('mixes stereo down to mono', () {
      final w = decodeWav(
        wav16(channels: 2, samples: [16384, -16384, 8192, 8192], rate: 48000),
      );
      expect(w.sampleRate, 48000);
      expect(w.samples.length, 2);
      expect(w.samples[0], closeTo(0.0, 1e-4));
      expect(w.samples[1], closeTo(0.25, 1e-4));
    });

    test('rejects non-WAV data', () {
      expect(
        () => decodeWav(Uint8List.fromList(List.filled(64, 1))),
        throwsFormatException,
      );
    });
  });

  group('shipped sound library (real assets)', () {
    test('loads every recording into the engine', () async {
      final engine = FakeEngine();
      final lib = await SoundLibrary.load(engine);
      expect(lib.entries.length, greaterThanOrEqualTo(20));
      expect(engine.loadedLengths.length, lib.entries.length);
      // every sound is a real recording: at least 100 ms of audio
      for (final n in engine.loadedLengths) {
        expect(n, greaterThan(4400));
      }
      expect(lib.bySlug('woodblock-classic'), isNotNull);
      expect(
        lib.entries.where((e) => e.category == 'Woodblock').length,
        greaterThanOrEqualTo(4),
      );
    });

    test('default roles: warm claves (beat 4 semitones lower) and cowbell', () async {
      final engine = FakeEngine();
      final lib = await SoundLibrary.load(engine);
      final roles = defaultRolesFor(lib);
      expect(
        roles[SoundRole.beat]!.soundId,
        lib.bySlug('claves-warm')!.engineId,
      );
      expect(roles[SoundRole.accent]!.soundId, lib.bySlug('claves-warm')!.engineId);
      expect(roles[SoundRole.accent]!.semitones, 0);
      expect(roles[SoundRole.beat]!.semitones, -4);
      expect(
        roles[SoundRole.countInAccent]!.soundId,
        lib.bySlug('cowbell-open')!.engineId,
      );
    });
  });

  group('voice library (real assets)', () {
    test('loads sixteen words in order with their anchors', () async {
      final engine = FakeEngine();
      final v = await VoiceLibrary.load(engine);
      expect(v.available, isTrue);
      expect(v.wordSoundIds.length, 16);
      expect(engine.names.sublist(engine.names.length - 16).first, 'Voice one');
      expect(engine.names.last, 'Voice sixteen');
      expect(engine.anchors.length, 16);
      for (final a in engine.anchors.values) {
        expect(a, inInclusiveRange(10, 80));
      }
      // each word is a real recording: 150 ms .. 1 s (at 24 kHz)
      for (final n in engine.loadedLengths) {
        expect(n, inInclusiveRange(3600, 24000));
      }
    });
  });

  group('cue library (real assets)', () {
    test('loads all ten section words, one per cue', () async {
      final engine = FakeEngine();
      final cues = await CueLibrary.load(engine);
      expect(cues.available, isTrue);
      expect(cues.wordSoundIds.length, CueWord.values.length);
      expect(cues.wordSoundIds.every((id) => id >= 0), isTrue);
      expect(
        cues.wordSoundIds.toSet().length,
        CueWord.values.length,
        reason: 'distinct sounds',
      );
      for (final n in engine.loadedLengths) {
        expect(n, inInclusiveRange(4000, 25000));
      }
      expect(engine.names.last, 'Voice Turnaround');
      expect(engine.names.contains('Voice Chorus'), isTrue);
      expect(engine.names.contains('Voice Break'), isTrue);
    });

    test('an empty library is not available', () {
      expect(const CueLibrary([]).available, isFalse);
      expect(const CueLibrary([-1, -1]).available, isFalse);
    });
  });

  group('decay scale', () {
    test('far right is natural, left is progressively shorter', () {
      expect(sliderToDecayMs(1.0), 0);
      expect(sliderToDecayMs(0.0), closeTo(10, 0.01));
      var prev = 0.0;
      for (var i = 0; i <= 19; i++) {
        final ms = sliderToDecayMs(i / 20);
        expect(ms, greaterThan(prev));
        prev = ms;
      }
      expect(sliderToDecayMs(0.95), inInclusiveRange(80, 200));
    });

    test('round trips', () {
      for (final v in [0.0, 0.2, 0.5, 0.9]) {
        expect(decayMsToSlider(sliderToDecayMs(v)), closeTo(v, 1e-9));
      }
      expect(decayMsToSlider(0), 1.0);
      expect(decayLabel(0), 'Natural');
      expect(decayLabel(80.4), '80 ms');
    });
  });
}
