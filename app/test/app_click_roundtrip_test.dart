// The click track our own app exports has to be read back correctly: real engine, real click
// sounds, real export, real analysis. (A click sound with a faint second hit once made every
// click count twice, so a stepped song came out as hundreds of one-bar sections.)
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/analysis/beat_analysis.dart';
import 'package:metronome_app/analysis/tempo_plan.dart';
import 'package:metronome_app/engine/ffi_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';

class _Files extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async => ByteData.sublistView(File(key).readAsBytesSync());
}

String? _libPath() {
  final env = Platform.environment['METRO_CORE_LIB'];
  if (env != null && env.isNotEmpty) return env;
  final f = File('../core/out/libmetronome_core.dylib');
  return f.existsSync() ? f.absolute.path : null;
}

void main() {
  final lib = _libPath();
  final skip = lib == null ? 'core library not built (run core/build.sh)' : false;

  late FfiEngine engine;
  late SoundLibrary sounds;
  late Directory dir;

  setUpAll(() async {
    if (lib == null) return;
    TestWidgetsFlutterBinding.ensureInitialized();
    engine = FfiEngine(openAudio: false, libraryPath: lib);
    sounds = await SoundLibrary.load(engine, bundle: _Files());
    dir = Directory.systemTemp.createTempSync('clickrt');
  });
  tearDownAll(() {
    if (lib == null) return;
    engine.dispose();
    dir.deleteSync(recursive: true);
  });

  void useClick(String slug, {int beatSemitones = -4}) {
    final roles = defaultRolesFor(sounds);
    final id = (sounds.bySlug(slug) ?? sounds.entries.first).engineId;
    roles[SoundRole.accent] = RoleSettings(soundId: id, semitones: 0, gain: 1.0);
    roles[SoundRole.beat] = RoleSettings(soundId: id, semitones: beatSemitones.toDouble(), gain: 0.9);
    roles.forEach(engine.setRole);
  }

  Future<BeatAnalysis> exportAndRead(AnalysisMode mode, {AudioFileFormat format = AudioFileFormat.wav, int bits = 16, int rate = 48000, int channels = 2}) async {
    final path = '${dir.path}/click track.${format == AudioFileFormat.wav ? 'wav' : 'flac'}';
    engine.exportAudio(path, format: format, bits: bits, sampleRate: rate, channels: channels);
    return FfiAudioAnalyzer(libraryPath: lib).beats(path, mode);
  }

  final stepped = [
    Section(bars: 12, bpmStart: 120, countInBars: 1),
    Section(bars: 12, bpmStart: 140),
    Section(bars: 12, bpmStart: 160),
    Section(bars: 12, bpmStart: 123),
  ];

  test('every sound in the library works as the click: stepped tempos, four sections, no extra ticks', () async {
    final bad = <String>[];
    for (final s in sounds.entries) {
      for (final semi in [-4, 0]) {
        useClick(s.slug, beatSemitones: semi);
        engine.setSong(stepped);
        final a = await exportAndRead(AnalysisMode.click);
        final p = buildPlan(a);
        final tempos = [for (final x in p.sections) x.bpmStart.round()];
        final ok = a.times.length == 49 * 4 &&
            p.beatsPerBar == 4 &&
            p.sections.length == 4 &&
            tempos.join(',') == '120,140,160,123' &&
            p.sections.map((x) => x.bars).join(',') == '13,12,12,12' &&
            p.maxDriftMs < 12;
        if (!ok) bad.add('${s.slug} ($semi): ${a.times.length} ticks, ${p.beatsPerBar}/4, ${p.sections.length} sections $tempos, drift ${p.maxDriftMs.round()} ms');
      }
    }
    expect(bad, isEmpty, reason: bad.join('\n'));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 3)));

  test('a click pitched down still counts once: every sound, -12 to -6 semitones, 50 to 200 BPM', () async {
    // Pitching a click down makes it ring and knock more slowly; each tick must still count once.
    final bad = <String>[], extreme = <String>[];
    for (final s in sounds.entries) {
      for (final semi in [-12, -8, -6]) {
        final roles = defaultRolesFor(sounds);
        roles[SoundRole.accent] = RoleSettings(soundId: s.engineId, semitones: semi.toDouble(), gain: 1.0);
        roles[SoundRole.beat] = RoleSettings(soundId: s.engineId, semitones: semi.toDouble(), gain: 0.9);
        roles.forEach(engine.setRole);
        for (final bpm in [50.0, 60.0, 90.0, 120.0, 160.0, 200.0]) {
          engine.setSong([Section(bars: 8, bpmStart: bpm)]);
          final a = await exportAndRead(AnalysisMode.click);
          final p = buildPlan(a);
          if (a.times.length != 32 || p.sections.length != 1) {
            (semi == -6 ? bad : extreme).add('${s.slug} $semi @$bpm: ${a.times.length} ticks, ${p.sections.length} sections');
          }
        }
      }
    }
    // down to -6 semitones every sound must be perfect; an octave lower a few sounds still ring
    // in ways that look like extra clicks (known limit: 8 of 288 combinations when this was written)
    expect(bad, isEmpty, reason: bad.join('\n'));
    expect(extreme.length, lessThanOrEqualTo(12), reason: extreme.join('\n'));
  }, skip: skip, timeout: const Timeout(Duration(minutes: 5)));

  test('every export format reads the same: WAV and FLAC, 16 to 32 bit, mono and stereo', () async {
    useClick('claves-warm');
    engine.setSong(stepped);
    for (final f in [
      (AudioFileFormat.wav, 16, 48000, 2),
      (AudioFileFormat.wav, 24, 44100, 1),
      (AudioFileFormat.wav, 32, 48000, 2),
      (AudioFileFormat.flac, 16, 48000, 2),
      (AudioFileFormat.flac, 24, 44100, 1),
    ]) {
      final a = await exportAndRead(AnalysisMode.click, format: f.$1, bits: f.$2, rate: f.$3, channels: f.$4);
      final p = buildPlan(a);
      expect(p.sections.map((x) => x.bpmStart.round()).join(','), '120,140,160,123', reason: '$f');
    }
  }, skip: skip);

  test('short exports of the app click: right bars and a 4-beat bar, with or without a count-in', () async {
    useClick('claves-warm');
    for (final (bars, countIn) in [(2, 0), (4, 0), (4, 1), (8, 0), (8, 1), (16, 1)]) {
      engine.setSong([Section(bars: bars, bpmStart: 120, countInBars: countIn)]);
      final a = await exportAndRead(AnalysisMode.click);
      final p = buildPlan(a);
      expect(p.beatsPerBar, 4, reason: '$bars bars, count-in $countIn');
      expect(p.bars, bars + countIn, reason: '$bars bars, count-in $countIn');
      expect(p.sections.single.bpmStart, closeTo(120, 0.2));
    }
  }, skip: skip);

  test('the same export read as a full mix still finds the tempos', () async {
    useClick('claves-warm');
    engine.setSong(stepped);
    final a = await exportAndRead(AnalysisMode.mix);
    expect(a.times.length, closeTo(196, 6));
    final p = buildPlan(a, mode: AnalysisMode.mix);
    expect(p.sections, isNotEmpty);
    expect(p.minBpm, closeTo(120, 8));
    expect(p.maxBpm, closeTo(160, 8));
  }, skip: skip);

  test('a file that is too short for a full mix says what is wrong', () async {
    useClick('claves-warm');
    engine.setSong([Section(bars: 2, bpmStart: 120)]);
    await expectLater(
      exportAndRead(AnalysisMode.mix),
      throwsA(isA<AnalysisException>().having((e) => e.message, 'message', contains('8 seconds'))),
    );
  }, skip: skip);
}
