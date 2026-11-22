import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/ui/tempo_dial.dart';

void main() {
  Future<({List<int> values, ScrollController scroll, List<int> taps})> pump(
      WidgetTester tester) async {
    final values = <int>[];
    final taps = <int>[];
    final scroll = ScrollController();
    var bpm = 120;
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
                  onChanged: (v) => setState(() {
                    bpm = v;
                    values.add(v);
                  }),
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

  testWidgets('a vertical drag on the left of the dial turns it and does not scroll the page',
      (tester) async {
    final r = await pump(tester);
    final c = tester.getCenter(find.byType(TempoDial));
    // start on the ring at 9 o'clock and drag straight up: a plain vertical swipe
    final g = await tester.startGesture(c + const Offset(-100, 0));
    await tester.pump();
    for (var i = 1; i <= 8; i++) {
      await g.moveBy(const Offset(0, -10));
      await tester.pump();
    }
    await g.up();
    expect(r.values, isNotEmpty);
    expect(r.values.first, lessThan(120), reason: '9 o\'clock is below the middle');
    expect(r.values.last, greaterThan(r.values.first), reason: 'dragging up on the left raises the tempo');
    expect(r.scroll.offset, 0, reason: 'the page must not scroll');
  });

  testWidgets('touching the ring sets the tempo at once, without moving', (tester) async {
    final r = await pump(tester);
    final c = tester.getCenter(find.byType(TempoDial));
    await tester.tapAt(c + const Offset(100, 0)); // 3 o'clock
    await tester.pump();
    expect(r.values.single, greaterThan(120));
  });

  testWidgets('a tap on the number opens the editor and leaves the tempo alone', (tester) async {
    final r = await pump(tester);
    await tester.tap(find.byKey(const Key('dial-bpm')));
    await tester.pump();
    expect(r.taps, [1]);
    expect(r.values, isEmpty);
  });

  testWidgets('the page still scrolls when dragged outside the dial', (tester) async {
    final r = await pump(tester);
    await tester.dragFrom(const Offset(20, 560), const Offset(0, -200));
    await tester.pump();
    expect(r.scroll.offset, greaterThan(0));
  });
}
