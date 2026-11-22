import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/tuner/mic_permission.dart';
import 'package:metronome_app/tuner/pitch_source.dart';
import 'package:metronome_app/tuner/tuner_controller.dart';
import 'package:metronome_app/tuner/tuner_settings.dart';
import 'package:metronome_app/tuner/tunings.dart';

double pw2(double x) => math.pow(2, x).toDouble();

Future<void> wait([int ms = 60]) => Future<void>.delayed(Duration(milliseconds: ms));

void main() {
  group('note arithmetic', () {
    test('names and frequencies', () {
      expect(noteName(40), 'E2');
      expect(noteName(69), 'A4');
      expect(noteName(61), 'C#4');
      expect(noteName(35), 'B1');
      expect(frequencyOfMidi(69), 440);
      expect(frequencyOfMidi(40), closeTo(82.4069, 0.0001));
      expect(frequencyOfMidi(36), closeTo(65.4064, 0.0001));
      expect(frequencyOfMidi(69, referenceHz: 432), 432);
      expect(frequencyOfMidi(81, referenceHz: 432), closeTo(864, 1e-9), reason: 'an octave up doubles');
    });

    test('cents', () {
      expect(centsBetween(440, 440), 0);
      expect(centsBetween(440 * pw2(1 / 12), 440), closeTo(100, 1e-9));
      expect(centsBetween(220, 440), closeTo(-1200, 1e-9));
      expect(centsBetween(440.254, 440), closeTo(1.0, 0.001), reason: '0.058 % is one cent');
    });
  });

  group('tunings', () {
    String notes(String id) => tuningById(id).notes.map(noteName).join(' ');

    test('the common ones are right', () {
      expect(notes('standard-e'), 'E2 A2 D3 G3 B3 E4');
      expect(notes('eb'), 'D#2 G#2 C#3 F#3 A#3 D#4');
      expect(notes('standard-d'), 'D2 G2 C3 F3 A3 D4');
      expect(notes('drop-d'), 'D2 A2 D3 G3 B3 E4');
      expect(notes('drop-csharp'), 'C#2 G#2 C#3 F#3 A#3 D#4');
      expect(notes('drop-c'), 'C2 G2 C3 F3 A3 D4');
      expect(notes('drop-b'), 'B1 F#2 B2 E3 G#3 C#4');
      expect(notes('drop-a'), 'A1 E2 A2 D3 F#3 B3');
      expect(notes('dadgad'), 'D2 A2 D3 G3 A3 D4');
      expect(notes('open-g'), 'D2 G2 D3 G3 B3 D4');
      expect(notes('open-d'), 'D2 A2 D3 F#3 A3 D4');
      expect(notes('open-e'), 'E2 B2 E3 G#3 B3 E4');
      expect(notes('7-standard'), 'B1 E2 A2 D3 G3 B3 E4');
      expect(notes('bass'), 'E1 A1 D2 G2');
    });

    test('drop tunings are the standard ones with the lowest string dropped a tone', () {
      final std = tuningById('standard-e').notes, drop = tuningById('drop-d').notes;
      expect(drop[0], std[0] - 2);
      expect(drop.sublist(1), std.sublist(1));
      final dropC = tuningById('drop-c').notes, stdD = tuningById('standard-d').notes;
      expect(dropC[0], stdD[0] - 2);
      expect(dropC.sublist(1), stdD.sublist(1));
    });

    test('unique ids, sensible names, strings ascending, within what the detector hears', () {
      expect(tunings.map((t) => t.id).toSet().length, tunings.length);
      for (final t in tunings) {
        expect(t.name, isNotEmpty);
        for (var i = 1; i < t.stringCount; i++) {
          expect(t.notes[i] >= t.notes[i - 1], isTrue, reason: '${t.name} is listed low to high');
        }
        expect(frequencyOfMidi(t.notes.first), greaterThan(30), reason: t.name);
        expect(frequencyOfMidi(t.notes.last), lessThan(700), reason: t.name);
      }
    });

    test('an unknown id falls back to standard', () {
      expect(tuningById('nope').id, 'standard-e');
      expect(tuningById(null).id, 'standard-e');
    });
  });

  group('settings', () {
    test('survive a round trip; bad values are repaired', () {
      final s = TunerSettings.fromJson(jsonDecode(jsonEncode(const TunerSettings(tuningId: 'drop-c', referenceHz: 432).toJson()))
          as Map<String, dynamic>);
      expect(s.tuningId, 'drop-c');
      expect(s.referenceHz, 432);
      final bad = TunerSettings.fromJson({'tuningId': 'gone', 'referenceHz': 9999});
      expect(bad.tuningId, 'standard-e');
      expect(bad.referenceHz, maxReferenceHz);
      expect(TunerSettings.fromJson({'referenceHz': 'x'}).referenceHz, 440);
      expect(const TunerSettings().copyWith(referenceHz: 10).referenceHz, minReferenceHz);
    });

    test('the file repository saves, loads, and shrugs off damage', () async {
      final dir = Directory.systemTemp.createTempSync('tuner_settings');
      addTearDown(() => dir.deleteSync(recursive: true));
      final repo = FileTunerSettingsRepository(directory: dir);
      expect((await repo.load()).tuningId, 'standard-e');
      await repo.save(const TunerSettings(tuningId: 'dadgad', referenceHz: 442));
      final again = await FileTunerSettingsRepository(directory: dir).load();
      expect(again.tuningId, 'dadgad');
      expect(again.referenceHz, 442);
      File('${dir.path}/metronome/tuner.json').writeAsStringSync('{{{');
      expect((await repo.load()).tuningId, 'standard-e');
    });
  });

  group('controller', () {
    late FakePitchSource source;
    late FakeMicrophonePermission perm;
    late MemoryTunerSettingsRepository repo;
    late TunerController c;

    setUp(() async {
      source = FakePitchSource();
      perm = FakeMicrophonePermission();
      repo = MemoryTunerSettingsRepository();
      c = TunerController(
        source: source,
        permission: perm,
        settings: repo,
        pollInterval: const Duration(milliseconds: 5),
        holdTime: const Duration(milliseconds: 120),
      );
      await c.ready;
    });
    tearDown(() => c.dispose());

    test('starts listening once the microphone is allowed', () async {
      expect(c.status, TunerStatus.idle);
      await c.start();
      expect(c.status, TunerStatus.listening);
      expect(source.running, isTrue);
      expect(perm.requests, 1);
      c.stop();
      expect(c.status, TunerStatus.idle);
      expect(source.running, isFalse);
    });

    test('a refused microphone is reported, and asking again works', () async {
      perm.result = MicAccess.denied;
      await c.start();
      expect(c.status, TunerStatus.denied);
      expect(source.startCount, 0, reason: 'never opened');
      perm.result = MicAccess.blocked;
      await c.start();
      expect(c.status, TunerStatus.blocked);
      perm.result = MicAccess.granted;
      await c.start();
      expect(c.status, TunerStatus.listening);
      await c.openSystemSettings();
      expect(perm.settingsOpened, 1);
    });

    test('no input device is reported', () async {
      source.canStart = false;
      await c.start();
      expect(c.status, TunerStatus.noInput);
      expect(c.listening, isFalse);
    });

    test('closing while the system is still asking does not start listening', () async {
      final f = c.start();
      c.stop();
      await f;
      expect(source.startCount, 0);
      expect(c.status, TunerStatus.idle);
    });

    test('auto mode picks the nearest string and reports cents to it', () async {
      await c.start();
      source.hear(82.41 * pw2(7 / 1200)); // E2, 7 cents sharp
      await wait();
      expect(c.targetString, 0);
      expect(c.cents, closeTo(7.0, 0.1));
      expect(c.frequency, closeTo(82.41 * pw2(7 / 1200), 0.01));
      source.hear(110.0 * pw2(-12 / 1200)); // A2, 12 flat
      await wait();
      expect(c.targetString, 1);
      expect(c.cents, closeTo(-12.0, 0.2));
      source.hear(329.63);
      await wait();
      expect(c.targetString, 5);
      expect(c.cents!.abs(), lessThan(0.1));
      expect(c.inTune, isTrue);
    });

    test('the tuning decides which note each string is aimed at', () async {
      c.setTuning(tuningById('drop-d'));
      await c.start();
      source.hear(73.42); // D2
      await wait();
      expect(c.targetString, 0);
      expect(c.cents!.abs(), lessThan(0.1), reason: 'D2 is in tune for the low string of drop D');
      c.setTuning(tuningById('standard-e'));
      await wait();
      expect(c.targetString, 0);
      expect(c.cents, closeTo(-200, 1), reason: 'in standard tuning D2 is a tone flat of E2');
    });

    test('a locked string is the target whatever you play', () async {
      await c.start();
      c.lockString(2); // D3
      source.hear(110.0); // A2
      await wait();
      expect(c.targetString, 2);
      expect(c.cents, closeTo(-500, 1), reason: 'A2 is a fourth below D3');
      c.lockString(null);
      await wait();
      expect(c.targetString, 1, reason: 'unlocked: nearest string again');
      c.lockString(99);
      expect(c.lockedString, isNull, reason: 'no such string');
    });

    test('changing tuning clears the lock', () async {
      c.lockString(3);
      c.setTuning(tuningById('bass'));
      expect(c.lockedString, isNull);
    });

    test('the reference pitch moves every target', () async {
      await c.start();
      c.setReferenceHz(432);
      expect(c.targetFrequency(0), closeTo(frequencyOfMidi(40, referenceHz: 432), 1e-9));
      source.hear(frequencyOfMidi(40, referenceHz: 432));
      await wait();
      expect(c.cents!.abs(), lessThan(0.05));
      c.setReferenceHz(1000);
      expect(c.referenceHz, maxReferenceHz);
      c.setReferenceHz(300);
      expect(c.referenceHz, minReferenceHz);
      c.setReferenceHz(440.04);
      expect(c.referenceHz, 440.0, reason: 'kept to a tenth of a hertz');
    });

    test('the target does not flicker between two strings', () async {
      await c.start();
      source.hear(110.0);
      await wait();
      expect(c.targetString, 1);
      // 130 cents sharp of A2 is still nearer to A2 than D3 (500 cents above), and a note
      // pushed towards another string only switches when that one is clearly nearer
      source.hear(110.0 * pw2(130 / 1200));
      await wait();
      expect(c.targetString, 1);
    });

    test('stray readings are ignored, a new note is followed at once', () async {
      await c.start();
      source.hear(110.0);
      await wait();
      source.hear(55.0); // a one-off octave slip
      await wait(12);
      source.hear(110.0);
      await wait();
      expect(c.frequency, closeTo(110.0, 0.5));
      source.hear(196.0);
      await wait(30);
      expect(c.frequency, closeTo(196.0, 0.5));
      expect(c.targetString, 3);
    });

    test('unclear sounds are not shown', () async {
      await c.start();
      source.hear(110.0, clarity: 0.6);
      await wait();
      expect(c.hasSignal, isFalse);
      source.reading = const PitchReading(valid: false, level: 0.3);
      await wait();
      expect(c.hasSignal, isFalse);
      expect(c.level, closeTo(0.3, 0.01), reason: 'the level bar still moves');
    });

    test('the last note stays for a moment after the string stops, then clears', () async {
      await c.start();
      source.hear(110.0);
      await wait();
      source.silence();
      await wait(40);
      expect(c.hasSignal, isTrue, reason: 'held');
      await wait(200);
      expect(c.hasSignal, isFalse);
      expect(c.cents, isNull);
      expect(c.targetString, isNull);
    });

    test('the gauge zooms in near the note, with some margin before it zooms out', () async {
      await c.start();
      source.hear(110.0 * pw2(30 / 1200));
      await wait();
      expect(c.fineMode, isFalse);
      source.hear(110.0 * pw2(5 / 1200));
      await wait(30);
      expect(c.fineMode, isTrue);
      source.hear(110.0 * pw2(10 / 1200));
      await wait(30);
      expect(c.fineMode, isTrue, reason: '10 cents is inside the margin');
      source.hear(110.0 * pw2(20 / 1200));
      await wait(30);
      expect(c.fineMode, isFalse);
    });

    test('in tune means within one cent', () async {
      await c.start();
      source.hear(110.0 * pw2(0.8 / 1200));
      await wait(30);
      expect(c.inTune, isTrue);
      source.hear(110.0 * pw2(1.6 / 1200));
      await wait(30);
      expect(c.inTune, isFalse);
    });

    test('choices are remembered', () async {
      c.setTuning(tuningById('drop-c'));
      c.setReferenceHz(442);
      await wait();
      expect(repo.settings.tuningId, 'drop-c');
      expect(repo.settings.referenceHz, 442);
      final c2 = TunerController(
          source: FakePitchSource(), permission: FakeMicrophonePermission(), settings: repo);
      await c2.ready;
      expect(c2.tuning.id, 'drop-c');
      expect(c2.referenceHz, 442);
      c2.dispose();
    });
  });
}
