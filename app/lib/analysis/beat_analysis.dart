/// Finding the beats in an audio file (the native core does the listening).
library;

import 'dart:ffi';
import 'dart:isolate';

import 'package:ffi/ffi.dart';

import '../engine/ffi_engine.dart' show openCoreLibrary;

/// What the file holds: a click track on its own (ticks are exact) or a full mix (beat tracking).
enum AnalysisMode { click, mix }

class BeatAnalysis {
  const BeatAnalysis({
    required this.duration,
    required this.times,
    required this.strengths,
    required this.confidence,
  });

  /// Length of the audio, seconds.
  final double duration;

  /// Beat (or tick) times, seconds.
  final List<double> times;

  /// 0..1: how strong the sound was at each beat (louder ticks are accents).
  final List<double> strengths;

  /// 0..1: how sure the analysis is.
  final double confidence;
}

/// Loudness and brightness of the audio from each beat to the next.
class AudioFeatures {
  const AudioFeatures(this.loud, this.bright);
  final List<double> loud;
  final List<double> bright;
}

class AnalysisException implements Exception {
  const AnalysisException(this.message);
  final String message;
  @override
  String toString() => message;
}

abstract class AudioAnalyzer {
  /// Throws [AnalysisException] with something readable when the file cannot be used.
  Future<BeatAnalysis> beats(String path, AnalysisMode mode);

  /// Null when the file cannot be read.
  Future<AudioFeatures?> features(String path, List<double> beatTimes);
}

typedef _AnalyzeN = Pointer<Void> Function(Pointer<Utf8>, Int32, Pointer<Int32>);
typedef _AnalyzeD = Pointer<Void> Function(Pointer<Utf8>, int, Pointer<Int32>);

/// The real analyzer: runs the native core on a background isolate so the screen stays alive.
class FfiAudioAnalyzer implements AudioAnalyzer {
  FfiAudioAnalyzer({this.libraryPath});
  final String? libraryPath;

  @override
  Future<BeatAnalysis> beats(String path, AnalysisMode mode) async {
    final lib = libraryPath;
    final r = await Isolate.run(() => _beatsSync(lib, path, mode.index));
    if (r.error == 1) {
      throw const AnalysisException("This file can't be read. Use a WAV, FLAC or MP3 file.");
    }
    if (r.error == 2) {
      throw AnalysisException(mode == AnalysisMode.click
          ? "Couldn't find any clicks in this file. Is it the click track on its own?"
          : "Couldn't find a steady beat in this file. A full mix needs at least about 8 seconds of music with a clear beat.");
    }
    return BeatAnalysis(
      duration: r.duration,
      times: r.times,
      strengths: r.strengths,
      confidence: r.confidence,
    );
  }

  @override
  Future<AudioFeatures?> features(String path, List<double> beatTimes) async {
    final lib = libraryPath;
    final r = await Isolate.run(() => _featuresSync(lib, path, beatTimes));
    return r == null ? null : AudioFeatures(r.$1, r.$2);
  }
}

class _BeatsResult {
  _BeatsResult(this.error, [this.duration = 0, this.times = const [], this.strengths = const [], this.confidence = 0]);
  final int error;
  final double duration;
  final List<double> times;
  final List<double> strengths;
  final double confidence;
}

_BeatsResult _beatsSync(String? libPath, String path, int mode) {
  final lib = openCoreLibrary(libPath);
  final analyze = lib.lookupFunction<_AnalyzeN, _AnalyzeD>('metro_analyze_beats');
  final count = lib.lookupFunction<Int32 Function(Pointer<Void>), int Function(Pointer<Void>)>('metro_analysis_count');
  final dur = lib.lookupFunction<Double Function(Pointer<Void>), double Function(Pointer<Void>)>('metro_analysis_duration');
  final conf = lib.lookupFunction<Float Function(Pointer<Void>), double Function(Pointer<Void>)>('metro_analysis_confidence');
  final copy = lib.lookupFunction<Int32 Function(Pointer<Void>, Pointer<Double>, Pointer<Float>, Int32),
      int Function(Pointer<Void>, Pointer<Double>, Pointer<Float>, int)>('metro_analysis_copy');
  final free = lib.lookupFunction<Void Function(Pointer<Void>), void Function(Pointer<Void>)>('metro_analysis_free');

  final p = path.toNativeUtf8();
  final err = calloc<Int32>();
  try {
    final a = analyze(p, mode, err);
    if (a == nullptr) return _BeatsResult(err.value == 0 ? 1 : err.value);
    try {
      final n = count(a);
      final t = calloc<Double>(n == 0 ? 1 : n);
      final s = calloc<Float>(n == 0 ? 1 : n);
      try {
        final got = copy(a, t, s, n);
        return _BeatsResult(
          0,
          dur(a),
          [for (var i = 0; i < got; i++) t[i]],
          [for (var i = 0; i < got; i++) s[i]],
          conf(a),
        );
      } finally {
        calloc.free(t);
        calloc.free(s);
      }
    } finally {
      free(a);
    }
  } finally {
    calloc.free(p);
    calloc.free(err);
  }
}

(List<double>, List<double>)? _featuresSync(String? libPath, String path, List<double> beats) {
  final lib = openCoreLibrary(libPath);
  final f = lib.lookupFunction<
      Int32 Function(Pointer<Utf8>, Pointer<Double>, Int32, Pointer<Float>, Pointer<Float>),
      int Function(Pointer<Utf8>, Pointer<Double>, int, Pointer<Float>, Pointer<Float>)>('metro_analyze_features');
  final n = beats.length;
  final p = path.toNativeUtf8();
  final t = calloc<Double>(n == 0 ? 1 : n);
  final loud = calloc<Float>(n == 0 ? 1 : n);
  final bright = calloc<Float>(n == 0 ? 1 : n);
  try {
    for (var i = 0; i < n; i++) {
      t[i] = beats[i];
    }
    if (f(p, t, n, loud, bright) != 0) return null;
    return ([for (var i = 0; i < n; i++) loud[i]], [for (var i = 0; i < n; i++) bright[i]]);
  } finally {
    calloc.free(p);
    calloc.free(t);
    calloc.free(loud);
    calloc.free(bright);
  }
}

/// A stand-in for tests: returns what it is given.
class FakeAudioAnalyzer implements AudioAnalyzer {
  FakeAudioAnalyzer({this.result, this.error, this.featuresResult});
  BeatAnalysis? result;
  String? error;
  AudioFeatures? featuresResult;
  final List<(String, AnalysisMode)> calls = [];

  @override
  Future<BeatAnalysis> beats(String path, AnalysisMode mode) async {
    calls.add((path, mode));
    if (error != null) throw AnalysisException(error!);
    return result!;
  }

  @override
  Future<AudioFeatures?> features(String path, List<double> beatTimes) async => featuresResult;
}
