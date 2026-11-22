// The tuner through the REAL C++ core: a synthetic guitar string goes in as microphone
// samples, a frequency comes out. Needs the built library (cd ../core && ./build.sh).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/tuner/pitch_source.dart';
import 'package:metronome_app/tuner/tunings.dart';

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

/// A plucked string: decaying harmonics, optionally slightly stiff.
Float32List pluck(double f0, {int n = 16384, int sr = 48000, double inharm = 0, double cents = 0}) {
  final f = f0 * math.pow(2, cents / 1200).toDouble();
  final rnd = math.Random(5);
  final phase = [for (var k = 0; k <= 12; k++) rnd.nextDouble() * 2 * math.pi];
  final out = Float64List(n);
  var sumSq = 0.0;
  for (var i = 0; i < n; i++) {
    final t = i / sr;
    var v = 0.0;
    for (var k = 1; k <= 12; k++) {
      final fk = k * f * math.sqrt(1 + inharm * k * k);
      if (fk > sr * 0.45) break;
      v += math.pow(k, -1.1) * math.exp(-t * 3 * (1 + 0.25 * k)) * math.sin(2 * math.pi * fk * t + phase[k]);
    }
    out[i] = v;
    sumSq += v * v;
  }
  final scale = 0.12 / math.sqrt(sumSq / n);
  return Float32List.fromList([for (final v in out) v * scale]);
}

void main() {
  final lib = _libPath();
  final skip = lib == null ? 'core library not built (run core/build.sh)' : false;

  group('FfiPitchSource against the real core', () {
    late FfiPitchSource src;
    setUp(() => src = FfiPitchSource(libraryPath: lib));
    tearDown(() => src.dispose());

    test('silence is not a note', () {
      src.feed(Float32List(16384));
      final r = src.read();
      expect(r.valid, isFalse);
      expect(r.frequency, 0);
    });

    test('every string of every tuning is read to within 0.15 cent', () {
      var worst = 0.0;
      for (final t in tunings) {
        for (final midi in t.notes) {
          final f = frequencyOfMidi(midi);
          src.stop();
          final fresh = FfiPitchSource(libraryPath: lib);
          fresh.feed(pluck(f, cents: 6.3));
          final r = fresh.read();
          fresh.dispose();
          expect(r.valid, isTrue, reason: '${t.name} ${noteName(midi)}');
          final err = centsBetween(r.frequency, f * math.pow(2, 6.3 / 1200)).abs();
          worst = math.max(worst, err);
          expect(err, lessThan(0.15), reason: '${t.name} ${noteName(midi)} read ${r.frequency} Hz');
        }
      }
      // ignore: avoid_print
      print('worst error over ${tunings.length} tunings: ${worst.toStringAsFixed(4)} cent');
    });

    test('a stiff string (real overtones) is read at its fundamental, within half a cent', () {
      for (final f in [82.41, 110.0, 196.0, 329.63]) {
        final s = FfiPitchSource(libraryPath: lib)..feed(pluck(f, inharm: 0.00018));
        final r = s.read();
        s.dispose();
        expect(centsBetween(r.frequency, f).abs(), lessThan(0.5), reason: '$f Hz');
      }
    });

    test('a change of note is followed after a fraction of a second of audio', () {
      src.feed(pluck(82.41));
      expect(centsBetween(src.read().frequency, 82.41).abs(), lessThan(0.15));
      src.feed(pluck(110.0, n: 8192)); // 170 ms of the next string
      expect(centsBetween(src.read().frequency, 110.0).abs(), lessThan(0.3));
    });

    test('readings carry a level for the meter', () {
      src.feed(pluck(196.0));
      final r = src.read();
      expect(r.level, greaterThan(0.01));
      expect(r.clarity, greaterThan(0.9));
    });
  }, skip: skip);
}
