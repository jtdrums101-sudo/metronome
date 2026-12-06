// A realistic microphone signal for the tuner: plucked strings that fade into a room with
// hum and noise, streamed to the REAL detector (C++ core) in the same 40 ms steps the app
// uses, with the real TunerController on top. Needs the built core (cd ../core && ./build.sh).
import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:metronome_app/tuner/mic_permission.dart';
import 'package:metronome_app/tuner/pitch_source.dart';
import 'package:metronome_app/tuner/tuner_controller.dart';

String? corePath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

class Pluck {
  const Pluck(this.atMs, this.hz, {this.amp = 1.0, this.decay = 1.1, this.glideCents = 14.0});
  final int atMs;
  final double hz;
  final double amp;

  /// Fundamental decay in 1/s (the overtones fade faster).
  final double decay;

  /// How sharp the string starts (it settles within ~100 ms), in cents.
  final double glideCents;
}

/// [seconds] of microphone signal at [sr]: the plucks, plus mains hum and room noise.
Float32List synth(
  List<Pluck> plucks, {
  required double seconds,
  int sr = 48000,
  double hum = 0.0,
  double humHz = 60,
  double noise = 0.0,
  double stiffness = 0.00015,
  int seed = 11,
}) {
  final n = (seconds * sr).round();
  final out = Float64List(n);
  final rnd = math.Random(seed);
  for (final p in plucks) {
    final start = (p.atMs / 1000 * sr).round();
    const parts = 10;
    final phase = [for (var k = 0; k <= parts; k++) rnd.nextDouble() * 2 * math.pi];
    final acc = List<double>.filled(parts + 1, 0);
    final scale = 0.16 * p.amp;
    for (var i = start; i < n; i++) {
      final t = (i - start) / sr;
      final glide = 1 + (math.pow(2, p.glideCents / 1200).toDouble() - 1) * math.exp(-t / 0.045);
      var v = 0.0;
      for (var k = 1; k <= parts; k++) {
        final f = k * p.hz * math.sqrt(1 + stiffness * k * k) * glide;
        if (f > sr * 0.45) break;
        acc[k] += 2 * math.pi * f / sr;
        v += math.pow(k, -1.1) * math.exp(-t * p.decay * (1 + 0.35 * (k - 1))) * math.sin(acc[k] + phase[k]);
      }
      // the pick: a short burst of noise
      v += (rnd.nextDouble() - 0.5) * 2.0 * math.exp(-t / 0.012);
      out[i] += v * scale;
    }
  }
  final res = Float32List(n);
  for (var i = 0; i < n; i++) {
    final t = i / sr;
    var v = out[i];
    if (hum > 0) {
      v += hum * (math.sin(2 * math.pi * humHz * t) + 0.6 * math.sin(2 * math.pi * 2 * humHz * t + 1) + 0.3 * math.sin(2 * math.pi * 3 * humHz * t + 2));
    }
    if (noise > 0) v += (rnd.nextDouble() + rnd.nextDouble() + rnd.nextDouble() - 1.5) * 2 * noise;
    res[i] = v.clamp(-1.0, 1.0);
  }
  return res;
}

class FedSource implements PitchSource {
  FedSource(this.inner);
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

/// What the display showed at each 40 ms step.
class Trace {
  Trace(this.cents, this.hz, this.target, this.stepMs);
  final List<double?> cents;
  final List<double?> hz;
  final List<int?> target;
  final int stepMs;

  int idx(int ms) => (ms / stepMs).round().clamp(0, cents.length - 1);

  /// Readings between [fromMs] and [toMs] that are on screen.
  List<double> shown(int fromMs, int toMs) =>
      [for (var i = idx(fromMs); i <= idx(toMs); i++) if (cents[i] != null) cents[i]!];

  /// Biggest jump between two consecutive on-screen readings in the window, in cents.
  double worstJump(int fromMs, int toMs) {
    var worst = 0.0;
    double? prev;
    for (var i = idx(fromMs); i <= idx(toMs); i++) {
      final c = cents[i];
      if (c == null) {
        prev = null;
        continue;
      }
      if (prev != null) worst = math.max(worst, (c - prev).abs());
      prev = c;
    }
    return worst;
  }

  /// The largest distance from [truth] among on-screen readings in the window.
  double worstError(int fromMs, int toMs, double truth) {
    var worst = 0.0;
    for (final c in shown(fromMs, toMs)) {
      worst = math.max(worst, (c - truth).abs());
    }
    return worst;
  }
}

/// Plays [audio] to the tuner, 40 ms at a time, and records what the display shows.
Future<Trace> play(
  Float32List audio, {
  required String? lib,
  int sr = 48000,
  int stepMs = 40,
  void Function(TunerController c)? setup,
}) async {
  final fed = FfiPitchSource(sampleRate: sr, libraryPath: lib);
  var ms = 0;
  final c = TunerController(
    source: FedSource(fed),
    permission: FakeMicrophonePermission(),
    pollInterval: const Duration(hours: 1), // ticks are driven by hand below
    clock: () => Duration(milliseconds: ms),
  );
  await c.ready;
  setup?.call(c);
  await c.start();
  final hop = (stepMs / 1000 * sr).round();
  final cents = <double?>[], hz = <double?>[], target = <int?>[];
  for (var off = 0; off + hop <= audio.length; off += hop) {
    fed.feed(Float32List.sublistView(audio, off, off + hop));
    ms += stepMs;
    c.tick();
    cents.add(c.cents);
    hz.add(c.frequency);
    target.add(c.targetString);
  }
  c.dispose();
  fed.dispose();
  return Trace(cents, hz, target, stepMs);
}
