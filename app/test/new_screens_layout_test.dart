// Layout audit of the song-creation screens (chooser, Type it, Tap along): at every window
// size we care about (small phone, phone, landscape phone, Windows window), at normal, large
// and huge text, with an Android navigation bar at the foot. Nothing may overflow, and the
// buttons that matter must be reachable (on screen, clear of the bar, after scrolling).
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/app.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/songs/song_repository.dart';

import 'controller_test.dart' show testLibrary;

const sizes = <(String, Size, double)>[
  ('small phone', Size(320, 568), 48), // the navigation bar is the last number
  ('phone', Size(360, 740), 48),
  ('large phone', Size(412, 915), 24),
  ('landscape phone', Size(800, 360), 0),
  ('Windows window', Size(1200, 800), 0),
];
const scales = [1.0, 1.3, 2.0];

class Launch {
  Launch(this.tester, this.size, this.bar);
  final WidgetTester tester;
  final Size size;
  final double bar;

  bool get wide => size.width >= 900;

  Future<void> toSongs() async {
    await tester.tap(find.text('Songs'));
    await tester.pumpAndSettle();
  }

  Future<void> openChooser() async {
    final b = find.byKey(Key(wide ? 'new-song' : 'create-first-song'));
    await tester.ensureVisible(b);
    await tester.pumpAndSettle();
    await tester.tap(b);
    await tester.pumpAndSettle();
  }

  /// The page's own vertical scroller (not a text field's inner one).
  Finder get scroller {
    // the newest page is last; skip the text field's own inner scroller
    final lists = find.byType(ListView);
    if (lists.evaluate().isNotEmpty) {
      return find
          .descendant(of: lists.last, matching: find.byType(Scrollable))
          .first;
    }
    return find.byType(Scrollable).last;
  }

  ScrollPosition get _pos => tester.state<ScrollableState>(scroller).position;

  Future<void> scrollToStart() async {
    _pos.jumpTo(_pos.minScrollExtent);
    await tester.pumpAndSettle();
  }

  /// A scrollable list in the foreground, scrolled as far as it goes.
  Future<void> scrollToEnd() async {
    if (find.byType(Scrollable).hitTestable().evaluate().isEmpty) return;
    _pos.jumpTo(_pos.maxScrollExtent);
    await tester.pumpAndSettle();
    _pos.jumpTo(_pos.maxScrollExtent);
    await tester.pumpAndSettle();
  }

  /// Scrolls the foreground list until [f] is built and on screen.
  Future<void> show(Finder f) async {
    // move the list itself (a drag could land on a text field and scroll that instead)
    _pos.jumpTo(_pos.minScrollExtent);
    await tester.pump();
    for (var i = 0; i < 400 && f.evaluate().isEmpty; i++) {
      _pos.jumpTo(
        (_pos.pixels + 150).clamp(_pos.minScrollExtent, _pos.maxScrollExtent),
      );
      await tester.pump();
    }
    expect(f, findsOneWidget, reason: 'could not scroll to it');
    await tester.ensureVisible(f);
    await tester.pumpAndSettle();
  }

  void reachable(Finder f, String what) {
    expect(f, findsOneWidget, reason: what);
    final r = tester.getRect(f);
    final usable = size.height - bar;
    expect(
      r.top,
      greaterThanOrEqualTo(-0.5),
      reason: '$what: top is on screen',
    );
    expect(
      r.bottom,
      lessThanOrEqualTo(usable + 0.5),
      reason: '$what: bottom ${r.bottom} is clear of the bar (usable $usable)',
    );
    expect(r.left, greaterThanOrEqualTo(-0.5), reason: '$what: left');
    expect(
      r.right,
      lessThanOrEqualTo(size.width + 0.5),
      reason: '$what: right ${r.right} of ${size.width}',
    );
  }

  void noOverflow(String where) =>
      expect(tester.takeException(), isNull, reason: where);

  Future<void> close() => tester.pumpWidget(const SizedBox());
}

Future<Launch> launch(
  WidgetTester tester,
  Size size,
  double bar,
  double scale,
) async {
  tester.view.physicalSize = size;
  tester.view.devicePixelRatio = 1.0;
  tester.view.padding = FakeViewPadding(bottom: bar);
  tester.view.viewPadding = FakeViewPadding(bottom: bar);
  tester.platformDispatcher.textScaleFactorTestValue = scale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearAllTestValues);
  await tester.pumpWidget(
    MetronomeApp(
      engine: FakeEngine(),
      library: testLibrary,
      songRepository: MemorySongRepository(),
    ),
  );
  await tester.pumpAndSettle();
  final l = Launch(tester, size, bar);
  await l.toSongs();
  return l;
}

void main() {
  for (final (name, size, bar) in sizes) {
    for (final scale in scales) {
      final label =
          '$name (${size.width.round()}x${size.height.round()}), text x$scale';

      testWidgets('chooser: $label', (tester) async {
        final l = await launch(tester, size, bar, scale);
        l.noOverflow('Songs screen');
        await l.openChooser();
        l.noOverflow('chooser');
        for (final k in ['new-blank', 'new-type', 'new-tap']) {
          await tester.ensureVisible(find.byKey(Key(k)));
          await tester.pumpAndSettle();
          l.reachable(find.byKey(Key(k)), k);
        }
        await l.close();
      });

      testWidgets('Type it: $label', (tester) async {
        final l = await launch(tester, size, bar, scale);
        await l.openChooser();
        await tester.ensureVisible(find.byKey(const Key('new-type')));
        await tester.tap(find.byKey(const Key('new-type')));
        await tester.pumpAndSettle();
        l.noOverflow('Type it, empty');
        // a long, messy song: every kind of part, and some that cannot be read
        await tester.enterText(
          find.byKey(const Key('song-text')),
          '128 bpm 4/4\nCount-in 2 Intro 8, Verse 16 x2, Pre-chorus @120-140, Chorus 16, '
          'Bridge 8 7/8, Guitar solo with a long name 12, 16, Break, Fill, Count-in 4 Outro 4 @90, End',
        );
        await tester.pump();
        l.noOverflow('Type it, with a long song');
        await l.scrollToEnd();
        l.noOverflow('Type it, scrolled to the end');
        l.reachable(find.byKey(const Key('type-create')), 'Create song button');
        l.reachable(find.byKey(const Key('type-summary')), 'summary');
        // every chip can be reached by scrolling back up
        await l.scrollToStart();
        for (final c in CueWord.values) {
          await l.show(find.byKey(Key('chip-${c.name}')));
          expect(
            find.byKey(Key('chip-${c.name}')),
            findsOneWidget,
            reason: c.label,
          );
        }
        await l.close();
      });

      testWidgets('Tap along: $label', (tester) async {
        final l = await launch(tester, size, bar, scale);
        await l.openChooser();
        await tester.ensureVisible(find.byKey(const Key('new-tap')));
        await tester.tap(find.byKey(const Key('new-tap')));
        await tester.pumpAndSettle();
        l.noOverflow('tempo step');
        await l.show(find.byKey(const Key('tap-toggle-pad')));
        await tester.tap(find.byKey(const Key('tap-toggle-pad')));
        await tester.pumpAndSettle();
        l.noOverflow('tempo step with the tap pad');
        await l.show(find.byKey(const Key('tap-meter-6-8')));
        await tester.tap(find.byKey(const Key('tap-meter-6-8')));
        await tester.pump();
        await l.scrollToEnd();
        l.reachable(find.byKey(const Key('tap-next')), 'Next');
        await tester.tap(find.byKey(const Key('tap-next')));
        await tester.pumpAndSettle();
        l.noOverflow('listening step');
        await l.scrollToStart();
        // tap every section type, as a song with many sections would
        for (final c in CueWord.values) {
          await l.show(find.byKey(Key('tap-${c.name}')));
          await tester.tap(find.byKey(Key('tap-${c.name}')));
          await tester.pump(const Duration(seconds: 4));
        }
        l.noOverflow('listening step with ten sections tapped');
        await l.scrollToEnd();
        l.reachable(find.byKey(const Key('tap-done')), 'Done');
        await tester.tap(find.byKey(const Key('tap-done')));
        await tester.pumpAndSettle();
        l.noOverflow('result step');
        await l.scrollToEnd();
        l.noOverflow('result step, scrolled to the end');
        l.reachable(find.byKey(const Key('tap-create')), 'Create song');
        await l.close();
      });
    }
  }
}
