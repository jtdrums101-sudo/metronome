import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

/// Opens a main screen by its name, on a phone (bottom bar: Metronome, Songs, Drums, More) or
/// on a wide window (side rail with every screen).
Future<void> goToTab(WidgetTester tester, String label) async {
  final bar = find.byKey(const Key('nav-bar'));
  final inBar = {'Metronome', 'Songs', 'Drums'}.contains(label);
  if (bar.evaluate().isNotEmpty && !inBar) {
    await tester.tap(find.descendant(of: bar, matching: find.text('More')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(Key('more-${label.toLowerCase()}')));
  } else if (bar.evaluate().isNotEmpty) {
    await tester.tap(find.descendant(of: bar, matching: find.text(label)));
  } else {
    await tester.tap(find.descendant(of: find.byKey(const Key('nav-rail')), matching: find.text(label)));
  }
  await tester.pumpAndSettle();
}
