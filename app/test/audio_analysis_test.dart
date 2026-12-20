import 'dart:io';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/analysis/beat_analysis.dart';
import 'package:metronome_app/analysis/tempo_plan.dart';

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

/// A 16-bit mono WAV file's bytes.
Uint8List wav(Float32List samples, int rate) {
  final data = ByteData(44 + samples.length * 2);
  void tag(int o, String t) {
    for (var i = 0; i < 4; i++) {
      data.setUint8(o + i, t.codeUnitAt(i));
    }
  }

  tag(0, 'RIFF');
  data.setUint32(4, 36 + samples.length * 2, Endian.little);
  tag(8, 'WAVE');
  tag(12, 'fmt ');
  data.setUint32(16, 16, Endian.little);
  data.setUint16(20, 1, Endian.little);
  data.setUint16(22, 1, Endian.little);
  data.setUint32(24, rate, Endian.little);
  data.setUint32(28, rate * 2, Endian.little);
  data.setUint16(32, 2, Endian.little);
  data.setUint16(34, 16, Endian.little);
  tag(36, 'data');
  data.setUint32(40, samples.length * 2, Endian.little);
  for (var i = 0; i < samples.length; i++) {
    data.setInt16(44 + i * 2, (samples[i].clamp(-1.0, 1.0) * 32767).round(), Endian.little);
  }
  return data.buffer.asUint8List();
}

/// A click track: beat times from a ramp (bars of 4, first beat of each bar louder).
(Float32List, List<double>) clickRamp(double bpm0, double bpm1, int bars, {int rate = 44100}) {
  final times = <double>[];
  var now = 1.0;
  final total = bars * 4;
  for (var k = 0; k < total; k++) {
    times.add(now);
    now += 60 / (bpm0 + (bpm1 - bpm0) * k / total);
  }
  final x = Float32List(((now + 1) * rate).round());
  for (var k = 0; k < times.length; k++) {
    final s0 = (times[k] * rate).round();
    final amp = k % 4 == 0 ? 0.9 : 0.5;
    for (var i = 0; i < 260 && s0 + i < x.length; i++) {
      x[s0 + i] += amp * math.sin(2 * math.pi * 1800 * i / rate) * math.exp(-i / 60);
    }
  }
  return (x, times);
}

void main() {
  final lib = _libPath();
  final skip = lib == null ? 'core library not built (run core/build.sh)' : false;

  group('through the real core', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('analysis'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('a ramping click track file becomes a gliding song, within a few milliseconds', () async {
      final (x, truth) = clickRamp(118, 142, 48);
      final path = '${dir.path}/ramp click.wav'; // a space in the name on purpose
      File(path).writeAsBytesSync(wav(x, 44100));
      final analyzer = FfiAudioAnalyzer(libraryPath: lib);
      final a = await analyzer.beats(path, AnalysisMode.click);
      expect(a.times.length, truth.length);
      for (var i = 0; i < truth.length; i++) {
        expect((a.times[i] - truth[i]).abs(), lessThan(0.0015), reason: 'beat $i');
      }
      final plan = buildPlan(a);
      expect(plan.beatsPerBar, 4);
      expect(plan.accentsFound, isTrue);
      expect(plan.sections, hasLength(1));
      expect(plan.sections.single.bars, 48);
      expect(plan.sections.single.bpmStart, closeTo(118, 0.5));
      expect(plan.sections.single.bpmEnd, closeTo(142, 0.7));
      final song = plan.toSong('id', 'Ramp');
      expect(song.sections.single.bpmEnd, closeTo(142, 0.7));
    }, skip: skip);

    test('features: a louder second half shows up', () async {
      final (x, truth) = clickRamp(120, 120, 16);
      final half = x.length ~/ 2;
      for (var i = 0; i < half; i++) {
        x[i] *= 0.1;
      }
      final path = '${dir.path}/f.wav';
      File(path).writeAsBytesSync(wav(x, 44100));
      final f = await FfiAudioAnalyzer(libraryPath: lib).features(path, truth);
      expect(f, isNotNull);
      expect(f!.loud.length, truth.length);
      final quiet = f.loud.take(10).reduce((a, b) => a + b) / 10;
      final loud = f.loud.skip(f.loud.length - 10).reduce((a, b) => a + b) / 10;
      expect(loud, greaterThan(quiet * 3));
    }, skip: skip);

    test('a file that is not audio, a missing file and silence give readable errors', () async {
      final analyzer = FfiAudioAnalyzer(libraryPath: lib);
      File('${dir.path}/note.wav').writeAsStringSync('hello, not audio');
      expect(analyzer.beats('${dir.path}/note.wav', AnalysisMode.click),
          throwsA(isA<AnalysisException>().having((e) => e.message, 'message', contains('WAV, FLAC or MP3'))));
      expect(analyzer.beats('${dir.path}/missing.wav', AnalysisMode.click), throwsA(isA<AnalysisException>()));
      File('${dir.path}/silent.wav').writeAsBytesSync(wav(Float32List(44100 * 3), 44100));
      expect(analyzer.beats('${dir.path}/silent.wav', AnalysisMode.click),
          throwsA(isA<AnalysisException>().having((e) => e.message, 'message', contains('click track'))));
      expect(await analyzer.features('${dir.path}/missing.wav', [1, 2]), isNull);
    }, skip: skip);
  });
}
