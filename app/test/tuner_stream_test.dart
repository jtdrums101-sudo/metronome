// A string ringing out in a real room, streamed to the REAL detector and the real tuner logic
// in 40 ms steps, as in the app. The needle must stay on the note while the string fades, and
// must not run off after hum, rumble or noise. (Needs the built core: cd ../core && ./build.sh.)
@Timeout(Duration(minutes: 5))
library;

import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/tuner/tunings.dart';

import 'tuner_sim.dart';

void main() {
  final lib = corePath();
  final skip = lib == null ? 'core library not built (run core/build.sh)' : false;
  final e2 = frequencyOfMidi(40);
  final a2 = frequencyOfMidi(45);
  const sharp = 12.0; // the E string is plucked 12 cents sharp
  final f = e2 * math.pow(2, sharp / 1200).toDouble();

  group('a string ringing out', () {
    for (final room in [
      (name: 'a quiet room', hum: 0.0, noise: 0.002),
      (name: 'some mains hum', hum: 0.006, noise: 0.004),
      (name: 'loud amp hum', hum: 0.02, noise: 0.006),
    ]) {
      for (final decay in [0.9, 1.6]) {
        test('${room.name}, fading at ${decay.toStringAsFixed(1)}/s: steady on the note, no jumps, no running off to hum',
            () async {
          final audio = synth([Pluck(500, f, decay: decay)], seconds: 8, hum: room.hum, noise: room.noise);
          final t = await play(audio, lib: lib);
          expect(t.worstError(900, 8000, sharp), lessThan(1.0), reason: 'every reading on screen is within a cent');
          expect(t.worstJump(900, 8000), lessThan(1.0), reason: 'the needle never jumps');
          expect(t.shown(900, 1500).length, greaterThan(10), reason: 'the note is on screen soon after the pluck');
          for (var i = t.idx(900); i < t.cents.length; i++) {
            if (t.cents[i] != null) expect(t.target[i], 0, reason: 'always the E string');
          }
        }, skip: skip);
      }
    }

    test('a pluck right as the tuner opens is picked up once it has listened to the room', () async {
      final audio = synth([Pluck(100, f, decay: 0.7)], seconds: 6, hum: 0.004, noise: 0.003);
      final t = await play(audio, lib: lib);
      expect(t.shown(1000, 3000).length, greaterThan(20), reason: 'on screen within the first second or so');
      expect(t.worstError(1000, 6000, sharp), lessThan(1.0));
    }, skip: skip);

    test('plucking the next string while the first is dying away: it appears within half a second', () async {
      for (final room in [(hum: 0.0, noise: 0.002), (hum: 0.006, noise: 0.004)]) {
        final audio =
            synth([Pluck(500, f, decay: 1.0), Pluck(4500, a2, decay: 1.0)], seconds: 9, hum: room.hum, noise: room.noise);
        final t = await play(audio, lib: lib);
        expect(t.worstError(900, 4400, sharp), lessThan(1.0), reason: 'the first string was steady');
        var shownAfter = -1;
        for (var ms = 4500; ms < 9000; ms += 40) {
          final i = t.idx(ms);
          if (t.target[i] == 1 && t.cents[i] != null && t.cents[i]!.abs() < 4) {
            shownAfter = ms - 4500;
            break;
          }
        }
        expect(shownAfter, inInclusiveRange(0, 500), reason: 'hum ${room.hum}: second string after $shownAfter ms');
        expect(t.worstError(5500, 8500, 0), lessThan(4.0), reason: 'and then it stays on the new string');
      }
    }, skip: skip);

    test('each of several plucks in a row is read right (retuning a string)', () async {
      // the same string tightened step by step: 30 flat, 15 flat, 5 flat, 1 sharp
      final steps = [-30.0, -15.0, -5.0, 1.0];
      final plucks = [
        for (var i = 0; i < steps.length; i++)
          Pluck(500 + i * 3500, e2 * math.pow(2, steps[i] / 1200).toDouble(), decay: 1.2),
      ];
      final t = await play(synth(plucks, seconds: 15, hum: 0.005, noise: 0.003), lib: lib);
      for (var i = 0; i < steps.length; i++) {
        final from = 500 + i * 3500 + 1000, to = 500 + i * 3500 + 3000;
        expect(t.worstError(from, to, steps[i]), lessThan(1.2), reason: 'pluck ${i + 1} (${steps[i]} c)');
      }
    }, skip: skip);
  });
}
