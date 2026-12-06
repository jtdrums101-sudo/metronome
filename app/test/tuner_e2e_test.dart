// Every string of every tuning, at several detunings, through the REAL detector (C++ core,
// via FFI) and the real tuner logic, fed a plucked string the way the microphone would feed it:
// does it pick the right string, read the right number of cents, and call it in tune only when
// it is? Needs the built library (cd ../core && ./build.sh).
@Timeout(Duration(minutes: 8))
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/tuner/tunings.dart';

import 'tuner_sim.dart';

double pw2(double x) => math.pow(2, x).toDouble();

void main() {
  final lib = corePath();
  final skip = lib == null ? 'core library not built (run core/build.sh)' : false;

  /// Plucks a string [cents] off its note and returns what the display settles on.
  Future<({double? cents, int? target, bool tuned})> hear(
    Tuning tuning,
    int string,
    double cents, {
    double ref = 440,
    int sr = 48000,
    double stiffness = 0,
    double noise = 0.0015,
    double hum = 0,
  }) async {
    final hz = frequencyOfMidi(tuning.notes[string], referenceHz: ref) * pw2(cents / 1200);
    final audio = synth([Pluck(520, hz, decay: 1.0, glideCents: 0)],
        seconds: 1.7, sr: sr, stiffness: stiffness, noise: noise, hum: hum, seed: string * 7 + 3);
    final t = await play(audio, lib: lib, sr: sr, setup: (c) {
      c.setTuning(tuning);
      c.setReferenceHz(ref);
    });
    return (cents: t.cents.last, target: t.target.last, tuned: t.cents.last != null && t.cents.last!.abs() <= 1.0);
  }

  group('every string of every tuning, end to end', () {
    test('right string, right cents, right in-tune verdict', () async {
      var checked = 0;
      var worst = 0.0;
      for (final tn in tunings) {
        for (var s = 0; s < tn.stringCount; s++) {
          for (final off in [-23.0, 0.6, 1.6, 9.0]) {
            final r = await hear(tn, s, off);
            final what = '${tn.name} string ${tn.stringCount - s} ${noteName(tn.notes[s])} ${off >= 0 ? '+' : ''}$off c';
            expect(r.cents, isNotNull, reason: '$what: nothing on screen');
            expect(r.target, s, reason: '$what: wrong string');
            final err = (r.cents! - off).abs();
            worst = math.max(worst, err);
            expect(err, lessThan(0.3), reason: '$what: read ${r.cents!.toStringAsFixed(3)} c');
            expect(r.tuned, off.abs() <= 1.0, reason: '$what: in-tune verdict, read ${r.cents!.toStringAsFixed(2)} c');
            checked++;
          }
        }
      }
      // ignore: avoid_print
      print('$checked string readings, worst error ${worst.toStringAsFixed(4)} cent');
    }, skip: skip);

    test('also with real-string stiffness, noise and hum, at 44.1 kHz', () async {
      for (final tn in [tuningById('standard-e'), tuningById('drop-c'), tuningById('7-standard'), tuningById('bass')]) {
        for (var s = 0; s < tn.stringCount; s++) {
          for (final off in [-25.0, 4.0, 30.0]) {
            final r = await hear(tn, s, off, sr: 44100, stiffness: 0.00018, noise: 0.003, hum: 0.004);
            final what = '${tn.name} ${noteName(tn.notes[s])} ${off >= 0 ? '+' : ''}$off c @44.1k';
            expect(r.target, s, reason: what);
            // Hum within a couple of hertz of a string's own frequency (60 Hz next to B1 at
            // 61.7 Hz, 120 Hz next to A2 at 110 Hz) cannot be told apart from the string by any
            // tuner: it pulls the reading by up to about 2 cents. Everything else is within 1.
            expect((r.cents! - off).abs(), lessThan(2.0), reason: '$what read ${r.cents!.toStringAsFixed(2)}');
          }
        }
      }
    }, skip: skip);

    test('a different reference pitch moves every target', () async {
      for (final ref in [415.0, 432.0, 442.0, 466.0]) {
        final tn = tuningById('standard-e');
        for (var s = 0; s < tn.stringCount; s++) {
          final r = await hear(tn, s, 0, ref: ref);
          expect(r.target, s, reason: 'A4=$ref string $s');
          expect(r.cents!.abs(), lessThan(0.3), reason: 'A4=$ref ${noteName(tn.notes[s])}: ${r.cents}');
          expect(r.tuned, isTrue);
        }
      }
    }, skip: skip);

    test('a string played in the wrong tuning is clearly off, not mistaken for in tune', () async {
      // low E played while Drop D is selected: a whole tone sharp of the target
      final drop = tuningById('drop-d');
      final hz = frequencyOfMidi(40);
      final audio = synth([Pluck(520, hz, decay: 1.0, glideCents: 0)], seconds: 1.7, noise: 0.0015);
      final t = await play(audio, lib: lib, setup: (c) => c.setTuning(drop));
      expect(t.target.last, 0);
      expect(t.cents.last!, closeTo(200, 0.5));
      expect(t.cents.last!.abs() <= 1.0, isFalse);
    }, skip: skip);
  });
}
