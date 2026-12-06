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
    var ms = 0;

    /// Lets [n] readings go by (40 ms each, as in the app).
    void step([int n = 1]) {
      for (var i = 0; i < n; i++) {
        ms += 40;
        c.tick();
      }
    }

    /// A quiet room: no pitch, a little noise.
    void room([double level = 0.001]) => source.reading = PitchReading(valid: false, level: level);

    /// A string is plucked and settles: the level jumps, the pitch is steady.
    void pluck(double hz, {double level = 0.2, double clarity = 0.97}) =>
        source.reading = PitchReading(valid: true, frequency: hz, clarity: clarity, level: level);

    /// Plays a note that rings out: [seconds] of readings with the level dying away.
    void ring(double hz, double seconds, {double level = 0.2, double decay = 1.2, double Function(int i)? junk}) {
      final n = (seconds * 25).round();
      for (var i = 0; i < n; i++) {
        final l = level * math.exp(-decay * i * 0.04);
        pluck(junk != null ? junk(i) : hz, level: l);
        step();
      }
    }

    /// The tuner is open and has listened to the room for a moment.
    Future<void> open({double roomLevel = 0.001}) async {
      await c.start();
      room(roomLevel);
      step(TunerController.warmUpTicks + 3);
    }

    setUp(() async {
      ms = 0;
      source = FakePitchSource();
      perm = FakeMicrophonePermission();
      repo = MemoryTunerSettingsRepository();
      c = TunerController(
        source: source,
        permission: perm,
        settings: repo,
        pollInterval: const Duration(hours: 1), // ticks are driven by hand
        clock: () => Duration(milliseconds: ms),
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
      await open();
      pluck(frequencyOfMidi(40) * pw2(7 / 1200)); // E2, 7 cents sharp
      step(12);
      expect(c.targetString, 0);
      expect(c.cents, closeTo(7.0, 0.1));
      expect(c.frequency, closeTo(frequencyOfMidi(40) * pw2(7 / 1200), 0.01));
      room();
      step(3);
      pluck(frequencyOfMidi(45) * pw2(-12 / 1200)); // A2, 12 flat
      step(12);
      expect(c.targetString, 1);
      expect(c.cents, closeTo(-12.0, 0.2));
      room();
      step(3);
      pluck(frequencyOfMidi(64)); // E4
      step(12);
      expect(c.targetString, 5);
      expect(c.cents!.abs(), lessThan(0.1));
      expect(c.inTune, isTrue);
    });

    test('the tuning decides which note each string is aimed at', () async {
      c.setTuning(tuningById('drop-d'));
      await open();
      pluck(frequencyOfMidi(38)); // D2
      step(12);
      expect(c.targetString, 0);
      expect(c.cents!.abs(), lessThan(0.1), reason: 'D2 is in tune for the low string of drop D');
      c.setTuning(tuningById('standard-e'));
      step(2);
      expect(c.targetString, 0);
      expect(c.cents, closeTo(-200, 1), reason: 'in standard tuning D2 is a tone flat of E2');
    });

    test('a locked string is the target whatever you play', () async {
      await open();
      c.lockString(2); // D3
      pluck(frequencyOfMidi(45)); // A2
      step(12);
      expect(c.targetString, 2);
      expect(c.cents, closeTo(-500, 1), reason: 'A2 is a fourth below D3');
      c.lockString(null);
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
      await open();
      c.setReferenceHz(432);
      expect(c.targetFrequency(0), closeTo(frequencyOfMidi(40, referenceHz: 432), 1e-9));
      pluck(frequencyOfMidi(40, referenceHz: 432));
      step(12);
      expect(c.cents!.abs(), lessThan(0.05));
      c.setReferenceHz(1000);
      expect(c.referenceHz, maxReferenceHz);
      c.setReferenceHz(300);
      expect(c.referenceHz, minReferenceHz);
      c.setReferenceHz(440.04);
      expect(c.referenceHz, 440.0, reason: 'kept to a tenth of a hertz');
    });

    test('the target does not flicker between two strings', () async {
      await open();
      pluck(frequencyOfMidi(45));
      step(12);
      expect(c.targetString, 1);
      // bent well sharp of A2 is still nearer to A2 than to D3
      for (var i = 1; i <= 30; i++) {
        pluck(frequencyOfMidi(45) * pw2(i * 4 / 1200));
        step();
      }
      expect(c.targetString, 1);
    });

    test('unclear sounds are not shown', () async {
      await open();
      pluck(frequencyOfMidi(45), clarity: 0.6);
      step(20);
      expect(c.hasSignal, isFalse);
      source.reading = const PitchReading(valid: false, level: 0.3);
      step(5);
      expect(c.hasSignal, isFalse);
      expect(c.level, closeTo(0.3, 0.01), reason: 'the level bar still moves');
    });

    test('nothing is shown while the tuner is still learning the room', () async {
      await c.start();
      pluck(frequencyOfMidi(45), level: 0.2);
      step(TunerController.warmUpTicks - 1);
      expect(c.hasSignal, isFalse, reason: 'half a second of listening first');
      step(8);
      expect(c.hasSignal, isTrue, reason: 'then a steady loud note is followed');
    });

    test('readings of no data at all (the detector has heard too little) are not taken for the room', () async {
      await c.start();
      source.reading = const PitchReading(); // level exactly 0: nothing heard yet
      step(5);
      room(0.02); // the real room: hum
      step(TunerController.warmUpTicks + 2);
      pluck(60.0, level: 0.02, clarity: 0.95); // hum looks like a clean 60 Hz tone
      step(30);
      expect(c.hasSignal, isFalse, reason: 'the room is a humming 0.02, so 60 Hz hum is not a note');
    });

    test('the pick\'s first moments do not move the display', () async {
      await open();
      // a pluck: the first 140 ms the string is still settling and the readings are junk
      pluck(frequencyOfMidi(45) * pw2(300 / 1200), level: 0.3);
      step(3);
      expect(c.hasSignal, isFalse, reason: 'junk during the attack is ignored');
      pluck(frequencyOfMidi(45), level: 0.25);
      step(8);
      expect(c.targetString, 1);
      expect(c.cents!.abs(), lessThan(0.5));
    });

    test('while a string rings out the needle stays put, however the tail looks', () async {
      await open(roomLevel: 0.002);
      final rnd = math.Random(4);
      // 6 s of ringing; after the first 1.5 s the readings are junk (clean-looking, random pitches)
      ring(frequencyOfMidi(40) * pw2(12 / 1200), 1.5);
      final settled = c.cents!;
      expect(settled, closeTo(12, 0.3));
      var worst = 0.0;
      double? prev = c.cents;
      final n = (4.5 * 25).round();
      for (var i = 0; i < n; i++) {
        final l = 0.2 * math.exp(-1.2 * (i + 38) * 0.04);
        pluck(30 + rnd.nextDouble() * 800, level: l); // junk
        step();
        final now = c.cents;
        if (now != null && prev != null) worst = math.max(worst, (now - prev).abs());
        prev = now ?? prev;
        if (now != null) expect((now - settled).abs(), lessThan(0.5), reason: 'tick $i');
      }
      expect(worst, lessThan(0.5), reason: 'no jumps');
    });

    test('hum louder than a fading note does not take over, nor appear later', () async {
      await open(roomLevel: 0.02); // a humming room
      pluck(60.0, level: 0.02, clarity: 0.97);
      step(25);
      expect(c.hasSignal, isFalse, reason: 'hum alone is not a note');
      // a real pluck, then it fades into the hum, which now reads as a clean 60 Hz tone
      ring(frequencyOfMidi(40), 1.0, level: 0.25, decay: 1.6);
      expect(c.targetString, 0);
      for (var i = 0; i < 200; i++) {
        pluck(60.0, level: 0.02, clarity: 0.97);
        step();
        if (c.cents != null) expect(c.cents!.abs(), lessThan(1), reason: 'tick $i: still E2, never the hum');
      }
      expect(c.hasSignal, isFalse, reason: 'after a while the display is let go');
    });

    test('a new string is shown quickly after a new pluck', () async {
      await open();
      ring(frequencyOfMidi(40), 1.0);
      expect(c.targetString, 0);
      // the next string, plucked while the first still rings
      pluck(frequencyOfMidi(45), level: 0.35);
      var ticks = 0;
      while (c.targetString != 1 && ticks < 40) {
        step();
        ticks++;
      }
      expect(c.targetString, 1);
      expect(ticks * 40, lessThanOrEqualTo(400), reason: 'within about a third of a second');
      expect(c.cents!.abs(), lessThan(0.2));
    });

    test('a different pitch with no new pluck is not believed at once', () async {
      await open();
      ring(frequencyOfMidi(40), 1.0, level: 0.2, decay: 0.2); // still ringing loudly
      expect(c.targetString, 0);
      // a stray reading of another pitch, a few times: ignored
      for (var i = 0; i < 4; i++) {
        pluck(frequencyOfMidi(52), level: 0.18);
        step();
      }
      expect(c.targetString, 0);
      expect(c.cents!.abs(), lessThan(1));
    });

    test('a single octave slip is ignored', () async {
      await open();
      pluck(frequencyOfMidi(45));
      step(12);
      pluck(frequencyOfMidi(33)); // octave down for one reading
      step();
      pluck(frequencyOfMidi(45));
      step(4);
      expect(c.frequency, closeTo(frequencyOfMidi(45), 0.05));
    });

    test('turning the peg is followed smoothly, without lag', () async {
      await open();
      // 1.5 s: a string 40 cents flat is tightened up to pitch
      var worstLag = 0.0;
      for (var i = 0; i <= 37; i++) {
        final truth = -40.0 + i * (40.0 / 37);
        pluck(frequencyOfMidi(45) * pw2(truth / 1200), level: 0.2 * math.exp(-0.15 * i * 0.04));
        step();
        if (i > 15) worstLag = math.max(worstLag, (c.cents! - truth).abs());
      }
      expect(worstLag, lessThan(4.0), reason: 'the display keeps up with the string');
      expect(c.cents!.abs(), lessThan(4.0));
    });

    test('the last note is held for a moment after the string fades, then the display clears', () async {
      await open();
      ring(frequencyOfMidi(45), 1.5, decay: 3.0);
      expect(c.hasSignal, isTrue);
      room();
      step(15); // 0.6 s
      expect(c.hasSignal, isTrue, reason: 'held, so it can still be read');
      expect(c.held, isTrue, reason: 'and it says so: this is not a live reading');
      step(60); // 2.4 s later
      expect(c.hasSignal, isFalse);
      expect(c.cents, isNull);
      expect(c.targetString, isNull);
    });

    test('a live reading is not marked as held', () async {
      await open();
      pluck(frequencyOfMidi(45));
      step(12);
      expect(c.held, isFalse);
    });

    test('the gauge zooms in near the note, with some margin before it zooms out', () async {
      await open();
      pluck(frequencyOfMidi(45) * pw2(30 / 1200));
      step(12);
      expect(c.fineMode, isFalse);
      for (final (cents, zoomed) in [(5.0, true), (10.0, true), (20.0, false)]) {
        pluck(frequencyOfMidi(45) * pw2(cents / 1200));
        step(12);
        expect(c.fineMode, zoomed, reason: '$cents cents');
      }
    });

    test('in tune means within one cent', () async {
      await open();
      pluck(frequencyOfMidi(45) * pw2(0.8 / 1200));
      step(12);
      expect(c.inTune, isTrue);
      pluck(frequencyOfMidi(45) * pw2(1.6 / 1200));
      step(12);
      expect(c.inTune, isFalse);
    });

    test('choices are remembered', () async {
      c.setTuning(tuningById('drop-c'));
      c.setReferenceHz(442);
      await Future<void>.delayed(const Duration(milliseconds: 30));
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
