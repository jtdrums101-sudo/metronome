// The spoken count must land ON the beat. Real core, real recordings: render a count-in with
// the voice only, find where each word really starts in the audio and where its vowel lands,
// and compare with the beat. (Words start early by their "anchor" so the vowel meets the beat.)
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/ffi_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

/// 1 ms-hop, 5 ms-window RMS envelope of mono samples.
List<double> envelope(List<double> x, int rate) {
  final win = (rate * 0.005).round(), hop = (rate * 0.001).round();
  return [
    for (var i = 0; i + win < x.length; i += hop)
      math.sqrt(
        [for (var k = i; k < i + win; k++) x[k] * x[k]]
                .fold(0.0, (a, b) => a + b) /
            win,
      ),
  ];
}

({List<double> samples, int rate}) readWav(String path, {int channels = 1}) {
  final b = File(path).readAsBytesSync();
  final bd = ByteData.sublistView(b);
  final rate = bd.getUint32(24, Endian.little);
  final ch = bd.getUint16(22, Endian.little);
  final frames = (b.length - 44) ~/ (2 * ch);
  return (
    samples: [
      for (var i = 0; i < frames; i++)
        bd.getInt16(44 + i * 2 * ch, Endian.little) / 32768.0,
    ],
    rate: rate,
  );
}

void main() {
  final lib = _libPath();
  final skip = lib == null
      ? 'core library not built (run core/build.sh)'
      : false;

  test('every spoken count-in word lands on its beat, at slow and fast tempos', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    final e = FfiEngine(openAudio: false, libraryPath: lib);
    addTearDown(e.dispose);
    final voice = await VoiceLibrary.load(e);
    expect(voice.available, isTrue);
    final manifest = jsonDecode(
      File('assets/voice/library.json').readAsStringSync(),
    ) as List;
    final dir = Directory.systemTemp.createTempSync('timing');
    addTearDown(() => dir.deleteSync(recursive: true));

    final worst = <String>[];
    for (final bpm in [60.0, 100.0, 140.0, 200.0]) {
      // 4/4, a 1-bar count-in then 1 bar; voice only, counting the count-in
      e.setSong([Section(bars: 1, bpmStart: bpm, countInBars: 1)]);
      e.setVoice(
        enabled: true,
        gain: 1.0,
        muteClick: true,
        wordIds: voice.wordSoundIds,
        countInOnly: true,
      );
      final path = '${dir.path}/c$bpm.wav';
      e.exportWav(path);
      final out = readWav(path, channels: 2);
      final mono = out.samples; // left channel
      final rate = out.rate;
      final env = envelope(mono, rate);
      final msPerBeat = 60000 / bpm;

      for (var i = 0; i < 4; i++) {
        final m = manifest[i] as Map;
        final ref = readWav('assets/voice/${m['file']}');
        final refEnv = envelope(ref.samples, ref.rate);
        final refPeak = refEnv.reduce(math.max);
        final onset50 = refEnv.indexWhere(
          (v) => v >= 0.5 * refPeak,
        ); // ms into the word
        final anchor = (m['anchorMs'] as num).toDouble();
        final beatMs = i * msPerBeat;
        // find where the word starts in the render: best match of the word's envelope shape
        final length = math.min(refEnv.length, 250); // the opening 250 ms
        var bestLag = 0;
        var bestScore = double.infinity;
        final expectStart = beatMs - anchor;
        for (
          var lag = (expectStart - 60).round();
          lag <= (expectStart + 60).round();
          lag++
        ) {
          if (lag < 0) continue;
          var d = 0.0;
          for (var k = 0; k < length; k += 2) {
            final a = lag + k < env.length ? env[lag + k] : 0.0;
            final r = refEnv[k];
            d += (a - r) * (a - r);
          }
          if (d < bestScore) {
            bestScore = d;
            bestLag = lag;
          }
        }
        final landsAt =
            bestLag + onset50; // ms: where the word's 50% point really lands
        final error =
            landsAt - beatMs - 10; // the design target is 10 ms after the beat
        final label =
            '${m['word']} @${bpm.round()}bpm: starts ${bestLag}ms (beat $beatMs), '
            'lands ${(landsAt - beatMs).toStringAsFixed(0)} ms after the beat';
        worst.add(label);
        // beat 1 cannot start before the audio does: allowed to be a little late by its anchor
        final tolerance = i == 0 ? anchor + 15 : 15;
        expect(error.abs(), lessThanOrEqualTo(tolerance), reason: label);
      }
    }
    // ignore: avoid_print
    print(worst.join('\n'));
  }, skip: skip);
}
