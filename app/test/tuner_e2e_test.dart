// Every string of every tuning, at several detunings, through the REAL detector (C++ core,
// via FFI) and the real tuner logic: does it pick the right string, read the right number of
// cents, and call it in tune only when it is? Needs the built library (cd ../core && ./build.sh).
@Timeout(Duration(minutes: 5))
library;

import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/tuner/mic_permission.dart';
import 'package:metronome_app/tuner/pitch_source.dart';
import 'package:metronome_app/tuner/tuner_controller.dart';
import 'package:metronome_app/tuner/tunings.dart';

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

/// A plucked string: decaying harmonics, optionally stiff and noisy.
Float32List pluck(double f0,
    {int n = 16384, int sr = 48000, double inharm = 0, double noise = 0, int seed = 5}) {
  final rnd = math.Random(seed);
  final phase = [for (var k = 0; k <= 12; k++) rnd.nextDouble() * 2 * math.pi];
  final out = Float64List(n);
  var sumSq = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / sr;
    var v = 0.0;
    for (var k = 1; k <= 12; k++) {
      final fk = k * f0 * math.sqrt(1 + inharm * k * k);
      if (fk > sr * 0.45) break;
      v += math.pow(k, -1.1) * math.exp(-t * 3 * (1 + 0.25 * k)) * math.sin(2 * math.pi * fk * t + phase[k]);
    }
    out[i] = v;
    sumSq += v * v;
  }
  final scale = 0.12 / math.sqrt(sumSq / n);
  final nz = noise * 0.12;
  return Float32List.fromList([
    for (final v in out) v * scale + (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) * 2 * nz,
  ]);
}

/// Reads from the real detector, which the test feeds (no microphone is opened).
class _FedSource implements PitchSource {
  _FedSource(this.inner);
  final FfiPitchSource inner;
  @override
  bool start() => true;
  @override
  void stop() {}
  @override
  PitchReading read() => inner.read();
  @override
  void dispose() => inner.dispose();
}

Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 35));

void main() {
  final lib = _libPath();
  final skip = lib == null ? 'core library not built (run core/build.sh)' : false;

  group('every string of every tuning, end to end', () {
    Future<TunerController> listenTo(Float32List audio, Tuning tuning, {double ref = 440}) async {
      final fed = FfiPitchSource(libraryPath: lib)..feed(audio);
      final c = TunerController(
        source: _FedSource(fed),
        permission: FakeMicrophonePermission(),
        pollInterval: const Duration(milliseconds: 5),
      );
      await c.ready;
      c.setTuning(tuning);
      c.setReferenceHz(ref);
      await c.start();
      await settle();
      return c;
    }

    test('right string, right cents, right in-tune verdict (clean tones)', () async {
      var checked = 0;
      var worst = 0.0;
      for (final tn in tunings) {
        for (var s = 0; s < tn.stringCount; s++) {
          final target = frequencyOfMidi(tn.notes[s]);
          for (final off in [-40.0, -10.0, -1.6, 0.0, 0.6, 1.6, 10.0, 40.0]) {
            final c = await listenTo(pluck(target * math.pow(2, off / 1200).toDouble()), tn);
            final what = '${tn.name} string ${tn.stringCount - s} ${noteName(tn.notes[s])} ${off >= 0 ? '+' : ''}$off c';
            expect(c.hasSignal, isTrue, reason: '$what: nothing heard');
            expect(c.targetString, s, reason: '$what: wrong string');
            final err = (c.cents! - off).abs();
            worst = math.max(worst, err);
            expect(err, lessThan(0.2), reason: '$what: read ${c.cents!.toStringAsFixed(3)} c');
            expect(c.inTune, off.abs() <= 1.0, reason: '$what: in-tune verdict, read ${c.cents!.toStringAsFixed(2)} c');
            c.dispose();
            checked++;
          }
        }
      }
      // ignore: avoid_print
      print('$checked string readings, worst error ${worst.toStringAsFixed(4)} cent');
    });

    test('also with real-string stiffness and noise, and at 44.1 kHz', () async {
      for (final tn in [tuningById('standard-e'), tuningById('drop-c'), tuningById('7-standard'), tuningById('bass')]) {
        for (var s = 0; s < tn.stringCount; s++) {
          final target = frequencyOfMidi(tn.notes[s]);
          for (final off in [-25.0, -3.0, 0.0, 4.0, 30.0]) {
            for (final sr in [48000, 44100]) {
              final fed = FfiPitchSource(sampleRate: sr, libraryPath: lib)
                ..feed(pluck(target * math.pow(2, off / 1200).toDouble(),
                    sr: sr, inharm: 0.00018, noise: 0.056, seed: s * 13 + sr));
              final c = TunerController(
                  source: _FedSource(fed),
                  permission: FakeMicrophonePermission(),
                  pollInterval: const Duration(milliseconds: 5));
              await c.ready;
              c.setTuning(tn);
              await c.start();
              await settle();
              final what = '${tn.name} ${noteName(tn.notes[s])} ${off >= 0 ? '+' : ''}$off c @$sr';
              expect(c.targetString, s, reason: what);
              expect((c.cents! - off).abs(), lessThan(1.0), reason: '$what read ${c.cents!.toStringAsFixed(2)}');
              c.dispose();
            }
          }
        }
      }
    });

    test('a different reference pitch moves every target', () async {
      for (final ref in [415.0, 432.0, 442.0, 466.0]) {
        final tn = tuningById('standard-e');
        for (var s = 0; s < tn.stringCount; s++) {
          final f = frequencyOfMidi(tn.notes[s], referenceHz: ref);
          final c = await listenTo(pluck(f), tn, ref: ref);
          expect(c.targetString, s, reason: 'A4=$ref string $s');
          expect(c.cents!.abs(), lessThan(0.15), reason: 'A4=$ref ${noteName(tn.notes[s])}: ${c.cents}');
          expect(c.inTune, isTrue);
          c.dispose();
        }
      }
    });

    test('a string played in the wrong tuning is clearly off, not mistaken for in tune', () async {
      // low E played while Drop D is selected: a whole tone sharp of the target
      final c = await listenTo(pluck(frequencyOfMidi(40)), tuningById('drop-d'));
      expect(c.targetString, 0);
      expect(c.cents!, closeTo(200, 0.3));
      expect(c.inTune, isFalse);
      c.dispose();
    });
  }, skip: skip);
}
