import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/drums/drum.dart';
import 'package:metronome_app/drums/groove.dart';

void main() {
  group('regrid', () {
    test('sixteenths to eighths keeps the hits that are on the eighths, in the same place', () {
      final g = Groove.rows(id: 'a', name: 'a', rows: {
        Drum.kick: 'X... .... x... ....',
        Drum.hatClosed: 'x.x. x.x. x.x. x.x.',
        Drum.snare: '.... x... .... x...',
      });
      final e = g.regrid(2, 8);
      expect(e.stepsPerBeat, 2);
      expect(e.steps, 8);
      expect(e.hits[Drum.kick], [3, 0, 0, 0, 2, 0, 0, 0]);
      expect(e.hits[Drum.hatClosed], [2, 2, 2, 2, 2, 2, 2, 2]);
      expect(e.hits[Drum.snare], [0, 0, 2, 0, 0, 0, 2, 0]);
    });

    test('eighths to sixteenths spreads them out; off-grid hits are dropped', () {
      final g = Groove.rows(id: 'a', name: 'a', stepsPerBeat: 2, rows: {Drum.kick: 'x.x.x.x.'});
      final s = g.regrid(4, 16);
      expect(s.hits[Drum.kick]!.indexed.where((e) => e.$2 > 0).map((e) => e.$1), [0, 4, 8, 12]);
      final t = g.regrid(3, 12); // triplets: only the hits on the beat survive
      expect(t.hits[Drum.kick]!.indexed.where((e) => e.$2 > 0).map((e) => e.$1), [0, 3, 6, 9]);
    });
  });
}
