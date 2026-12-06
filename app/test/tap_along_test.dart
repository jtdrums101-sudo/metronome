import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/songs/tap_along.dart';

Duration s(double sec) => Duration(microseconds: (sec * 1e6).round());

void main() {
  group('TapTempo', () {
    test('needs four taps, then reads the tempo', () {
      final t = TapTempo();
      expect(t.tap(s(0)), isNull);
      expect(t.tap(s(0.5)), isNull);
      expect(t.tap(s(1.0)), isNull);
      expect(t.tap(s(1.5)), 120.0);
      expect(t.tap(s(2.0)), 120.0);
    });

    test('follows a tempo that is not a round number', () {
      final t = TapTempo();
      double? bpm;
      for (var i = 0; i < 8; i++) {
        bpm = t.tap(s(i * 60 / 93.7));
      }
      expect(bpm, closeTo(93.7, 0.1));
    });

    test('a long pause starts again, and extra taps do not drift', () {
      final t = TapTempo();
      for (var i = 0; i < 5; i++) {
        t.tap(s(i * 0.6));
      }
      expect(t.tap(s(10)), isNull, reason: 'new measurement');
      expect(t.count, 1);
      t.reset();
      expect(t.count, 0);
    });

    test('absurd tempos are kept in range', () {
      final fast = TapTempo();
      double? b;
      for (var i = 0; i < 6; i++) {
        b = fast.tap(s(i * 0.05));
      }
      expect(b, 300.0);
      final slow = TapTempo();
      for (var i = 0; i < 6; i++) {
        b = slow.tap(s(i * 2.4));
      }
      expect(b, 25.0, reason: '60 / 2.4 s');
    });
  });

  group('bars from taps', () {
    // 120 BPM in 4/4: a bar is 2 seconds
    List<TapMark> marks(List<(CueWord, double)> m) => [
      for (final (t, at) in m) TapMark(t, s(at)),
    ];

    test('each section lasts until the next tap, rounded to whole bars', () {
      final r = tapAlongResult(
        marks: marks([
          (CueWord.intro, 0),
          (CueWord.verse, 8.1),
          (CueWord.chorus, 40.3),
          (CueWord.outro, 72.0),
        ]),
        end: s(80.2),
        bpm: 120,
        beatsPerBar: 4,
      );
      expect(r.sections.map((x) => x.type), [
        CueWord.intro,
        CueWord.verse,
        CueWord.chorus,
        CueWord.outro,
      ]);
      expect(r.sections.map((x) => x.bars), [4, 16, 16, 4]);
      expect(r.totalBars, 40);
      expect(r.bpm, 120, reason: 'not fitted: the tempo is as given');
      expect(r.total, s(80.2));
      expect(r.sections.first.heard, s(8.1));
    });

    test('the meter sets the length of a bar', () {
      // 3/4 at 120 BPM: a bar is 1.5 seconds; 6/8 with the eighth at 180: 2 seconds
      final a = tapAlongResult(
        marks: marks([(CueWord.verse, 0)]),
        end: s(24),
        bpm: 120,
        beatsPerBar: 3,
      );
      expect(a.sections.single.bars, 16);
      final b = tapAlongResult(
        marks: marks([(CueWord.verse, 0)]),
        end: s(24),
        bpm: 180,
        beatsPerBar: 6,
      );
      expect(b.sections.single.bars, 12);
    });

    test(
      'a section is never less than one bar, and never more than the limit',
      () {
        final r = tapAlongResult(
          marks: marks([
            (CueWord.fill, 0),
            (CueWord.chorus, 0.2),
            (CueWord.end, 0.3),
          ]),
          end: s(0.3),
          bpm: 120,
          beatsPerBar: 4,
        );
        expect(r.sections.map((x) => x.bars), [1, 1, 1]);
        final huge = tapAlongResult(
          marks: marks([(CueWord.solo, 0)]),
          end: s(100000),
          bpm: 120,
          beatsPerBar: 4,
        );
        expect(huge.sections.single.bars, 999);
      },
    );

    test('no taps, no sections', () {
      final r = tapAlongResult(
        marks: const [],
        end: s(10),
        bpm: 120,
        beatsPerBar: 4,
      );
      expect(r.sections, isEmpty);
      expect(r.totalBars, 0);
    });

    test('fitting nudges the tempo so the song comes out in whole bars', () {
      // really 119.4 BPM (bar = 2.0101 s): 16 bars of verse and 16 of chorus, tapped at 120
      const real = 119.4;
      final bar = 4 * 60 / real;
      final r = tapAlongResult(
        marks: marks([
          (CueWord.verse, 0),
          (CueWord.chorus, 16 * bar),
          (CueWord.outro, 32 * bar),
        ]),
        end: s(32 * bar + 4 * bar),
        bpm: 120,
        beatsPerBar: 4,
        fit: true,
      );
      expect(r.sections.map((x) => x.bars), [16, 16, 4]);
      expect(r.bpm, closeTo(real, 0.1));
    });

    test('without fitting, a long song tapped at a slightly wrong tempo gets a bar wrong; with it, it does not', () {
      const real = 118.0;
      final bar = 4 * 60 / real;
      final m = marks([
        (CueWord.verse, 0),
        (CueWord.chorus, 60 * bar),
        (CueWord.outro, 120 * bar),
      ]);
      final end = s(124 * bar);
      final plain = tapAlongResult(
        marks: m,
        end: end,
        bpm: 120,
        beatsPerBar: 4,
      );
      final fitted = tapAlongResult(
        marks: m,
        end: end,
        bpm: 120,
        beatsPerBar: 4,
        fit: true,
      );
      expect(
        plain.sections.map((x) => x.bars),
        isNot([60, 60, 4]),
        reason: '1.7 % off over 124 bars',
      );
      expect(fitted.sections.map((x) => x.bars), [60, 60, 4]);
      expect(fitted.bpm, closeTo(real, 0.1));
    });

    test('fitting leaves a tempo that was already right alone', () {
      final r = tapAlongResult(
        marks: marks([(CueWord.verse, 0), (CueWord.chorus, 32)]),
        end: s(64),
        bpm: 120,
        beatsPerBar: 4,
        fit: true,
      );
      expect(r.bpm, 120);
      expect(r.sections.map((x) => x.bars), [16, 16]);
    });

    test('fitting with nothing to fit against does not break', () {
      final r = tapAlongResult(
        marks: marks([(CueWord.verse, 0)]),
        end: Duration.zero,
        bpm: 120,
        beatsPerBar: 4,
        fit: true,
      );
      expect(r.sections.single.bars, 1);
      expect(r.bpm, 120);
    });
  });
}
