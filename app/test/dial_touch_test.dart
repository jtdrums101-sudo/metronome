import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/state/metronome_controller.dart' show minBpm, maxBpm;
import 'package:metronome_app/ui/tempo_dial.dart';

const double dial = 240;

Future<({List<int> values, ScrollController scroll, List<int> taps})> pump(WidgetTester tester,
    {int start = 120}) async {
  final values = <int>[];
  final taps = <int>[];
  final scroll = ScrollController();
  var bpm = start;
  await tester.pumpWidget(MaterialApp(
    home: Scaffold(
      body: StatefulBuilder(
        builder: (context, setState) => ListView(
          controller: scroll,
          children: [
            const SizedBox(height: 40),
            Center(
              child: TempoDial(
                bpm: bpm,
                size: dial,
                onChanged: (v) => setState(() {
                  bpm = v;
                  values.add(v);
                }),
                center: const SizedBox(key: Key('dial-center'), width: 80, height: 80),
                onCenterTap: () => taps.add(1),
              ),
            ),
            const SizedBox(height: 1500),
          ],
        ),
      ),
    ),
  ));
  return (values: values, scroll: scroll, taps: taps);
}

/// Moves a finger around the dial from [fromDeg] to [toDeg] (clockwise positive,
/// measured from 12 o'clock) in 5 degree steps, at radius [r].
Future<void> sweep(WidgetTester tester, TestGesture g, Offset c, double r, double fromDeg, double toDeg) async {
  final step = toDeg >= fromDeg ? 5.0 : -5.0;
  for (var d = fromDeg + step; step > 0 ? d <= toDeg : d >= toDeg; d += step) {
    final a = d * math.pi / 180;
    await g.moveTo(c + Offset(r * math.sin(a), -r * math.cos(a)));
    await tester.pump();
  }
}

Offset onRing(Offset c, double r, double deg) =>
    c + Offset(r * math.sin(deg * math.pi / 180), -r * math.cos(deg * math.pi / 180));

void main() {
  const r = 100.0;

  testWidgets('touching the dial anywhere changes nothing', (tester) async {
    final res = await pump(tester);
    final c = tester.getCenter(find.byType(TempoDial));
    for (final deg in [0.0, 90.0, 180.0, 270.0, 45.0]) {
      final g = await tester.startGesture(onRing(c, r, deg));
      await tester.pump();
      await g.up();
      await tester.pump();
    }
    expect(res.values, isEmpty);
  });

  testWidgets('turning clockwise speeds up, anticlockwise slows down', (tester) async {
    final res = await pump(tester);
    final c = tester.getCenter(find.byType(TempoDial));
    var g = await tester.startGesture(onRing(c, r, 0));
    await sweep(tester, g, c, r, 0, 180);
    await g.up();
    expect(res.values, isNotEmpty);
    expect(res.values.last, closeTo(120 + 180 * TempoDial.bpmPerDegree, 1));
    expect(res.values, orderedEquals([...res.values]..sort()), reason: 'only ever faster');

    res.values.clear();
    g = await tester.startGesture(onRing(c, r, 0));
    await sweep(tester, g, c, r, 0, -90);
    await g.up();
    expect(res.values.last, lessThan(120 + 180 * TempoDial.bpmPerDegree));
    expect(res.values, orderedEquals([...res.values]..sort((a, b) => b.compareTo(a))),
        reason: 'only ever slower');
  });

  testWidgets('letting go and grabbing elsewhere continues from where the tempo was',
      (tester) async {
    final res = await pump(tester);
    final c = tester.getCenter(find.byType(TempoDial));
    var g = await tester.startGesture(onRing(c, r, 0));
    await sweep(tester, g, c, r, 0, 90);
    await g.up();
    await tester.pump();
    final after = res.values.last;
    res.values.clear();
    // grab at 7 o'clock, a completely different place
    g = await tester.startGesture(onRing(c, r, 210));
    await tester.pump();
    expect(res.values, isEmpty, reason: 'no jump on grab');
    await sweep(tester, g, c, r, 210, 240);
    await g.up();
    expect(res.values.last, closeTo(after + 30 * TempoDial.bpmPerDegree, 1));
  });

  testWidgets('three full turns go from the slowest to the fastest tempo', (tester) async {
    final res = await pump(tester, start: minBpm);
    final c = tester.getCenter(find.byType(TempoDial));
    final g = await tester.startGesture(onRing(c, r, 0));
    await sweep(tester, g, c, r, 0, 3 * 360 - 5);
    expect(res.values.last, greaterThan(maxBpm - 4));
    await sweep(tester, g, c, r, 3 * 360 - 5, 3 * 360 + 90); // turning on past the end
    await g.up();
    expect(res.values.last, maxBpm, reason: 'stops at the maximum');
  });

  testWidgets('one turn is a third of the range, which is fine enough to be precise', (tester) async {
    final res = await pump(tester);
    final c = tester.getCenter(find.byType(TempoDial));
    final g = await tester.startGesture(onRing(c, r, 0));
    await sweep(tester, g, c, r, 0, 355);
    await g.up();
    expect(res.values.last, closeTo(120 + (maxBpm - minBpm) * 355 / 1080, 1));
    // a small turn of 10 degrees moves the tempo by about 3 BPM, not 10 or more
    res.values.clear();
    final g2 = await tester.startGesture(onRing(c, r, 0));
    await sweep(tester, g2, c, r, 0, 10);
    await g2.up();
    expect((res.values.last - res.values.first).abs(), lessThanOrEqualTo(3));
  });

  testWidgets('reversing at the end responds at once', (tester) async {
    final res = await pump(tester, start: 295);
    final c = tester.getCenter(find.byType(TempoDial));
    final g = await tester.startGesture(onRing(c, r, 0));
    await sweep(tester, g, c, r, 0, 200); // far past the maximum
    expect(res.values.last, maxBpm);
    res.values.clear();
    await sweep(tester, g, c, r, 200, 170); // 30 degrees back
    await g.up();
    expect(res.values, isNotEmpty);
    expect(res.values.last, lessThan(maxBpm), reason: 'no wound-up excess to unwind first');
  });

  testWidgets('a vertical swipe on the dial turns it and does not scroll the page', (tester) async {
    final res = await pump(tester);
    final c = tester.getCenter(find.byType(TempoDial));
    // at 9 o'clock, moving straight up is a clockwise turn
    final g = await tester.startGesture(c + const Offset(-100, 0));
    await tester.pump();
    for (var i = 1; i <= 8; i++) {
      await g.moveBy(const Offset(0, -10));
      await tester.pump();
    }
    await g.up();
    expect(res.values, isNotEmpty);
    expect(res.values.last, greaterThan(120));
    expect(res.scroll.offset, 0, reason: 'the page must not scroll');
  });

  testWidgets('a tap on the middle presses the centre button and leaves the tempo alone', (tester) async {
    final res = await pump(tester);
    await tester.tap(find.byKey(const Key('dial-center')));
    await tester.pump();
    expect(res.taps, [1]);
    expect(res.values, isEmpty);
  });

  testWidgets('the page still scrolls when dragged outside the dial', (tester) async {
    final res = await pump(tester);
    await tester.dragFrom(const Offset(20, 560), const Offset(0, -200));
    await tester.pump();
    expect(res.scroll.offset, greaterThan(0));
  });
}
