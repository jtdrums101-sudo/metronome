import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/theme/app_theme.dart';

void main() {
  group('the red is the logo red', () {
    test('solid fill is exactly the measured logo colour', () {
      expect(Palette.red, const Color(0xFF991505));
    });
    test('the three reds share a hue (they are strengths of one colour)', () {
      double hue(Color c) => HSLColor.fromColor(c).hue;
      expect(hue(Palette.redBright), closeTo(hue(Palette.red), 3));
      expect(hue(Palette.redTint), closeTo(hue(Palette.red), 6));
    });
  });

  group('contrast (WCAG)', () {
    void atLeast(String what, Color fg, Color bg, double min) {
      final r = contrastRatio(fg, bg);
      expect(r, greaterThanOrEqualTo(min), reason: '$what is ${r.toStringAsFixed(2)}:1, needs $min:1');
    }

    test('text on buttons: white on the logo red is comfortably readable', () {
      atLeast('Start button label', Palette.onRed, Palette.red, 7);
    });

    test('small red text and icons are readable on every dark surface', () {
      for (final bg in [
        Palette.background,
        Palette.card,
        Palette.raised,
        Palette.navBar,
        Palette.chip,
        Palette.redContainer,
      ]) {
        atLeast('red tint on #${bg.toARGB32().toRadixString(16)}', Palette.redTint, bg, 4.5);
      }
    });

    test('thin red shapes (dial arc, slider, borders) clear the 3:1 minimum', () {
      atLeast('bright red on background', Palette.redBright, Palette.background, 3);
      atLeast('bright red on cards', Palette.redBright, Palette.card, 3);
      atLeast('bright red on raised surfaces', Palette.redBright, Palette.raised, 3);
    });

    test('body and secondary text', () {
      atLeast('text on background', Palette.text, Palette.background, 12);
      atLeast('text on cards', Palette.text, Palette.card, 12);
      atLeast('muted text on background', Palette.textMuted, Palette.background, 5);
      atLeast('muted text on cards', Palette.textMuted, Palette.card, 5);
      atLeast('muted text on raised surfaces', Palette.textMuted, Palette.raised, 4.5);
    });

    test('selected chips and the active nav indicator', () {
      atLeast('chip label on selected chip', Palette.onRedContainer, Palette.redContainer, 7);
      atLeast('red tint on the nav indicator', Palette.redTint, Palette.redContainer, 4.5);
    });

    test('supporting colours used for text and section strips', () {
      atLeast('count-in teal', Palette.teal, Palette.background, 4.5);
      atLeast('error text', Palette.error, Palette.background, 4.5);
      for (var i = 0; i < Palette.sectionColors.length; i++) {
        atLeast('section colour $i', Palette.section(i), Palette.card, 3);
      }
    });

    test('the section colours are all different, so neighbours are told apart', () {
      expect(Palette.sectionColors.toSet().length, Palette.sectionColors.length);
    });

    test('the section strip cycles through the palette', () {
      expect(Palette.section(0), Palette.section(Palette.sectionColors.length));
    });
  });

  group('the dark theme applies the palette', () {
    final t = buildTheme(Brightness.dark);
    test('surfaces are the maroon blacks', () {
      expect(t.scaffoldBackgroundColor, Palette.background);
      expect(t.colorScheme.surfaceContainer, Palette.card);
      expect(t.colorScheme.surfaceContainerLowest, Palette.navBar);
    });
    test('solid buttons use the logo red; text uses the tint', () {
      final filled = t.filledButtonTheme.style!.backgroundColor!.resolve({});
      expect(filled, Palette.red);
      expect(t.colorScheme.primary, Palette.redTint);
      expect(t.floatingActionButtonTheme.backgroundColor, Palette.red);
    });
    test('thin shapes use the brighter red', () {
      expect(t.sliderTheme.activeTrackColor, Palette.redBright);
    });
    test('the light theme still builds', () {
      expect(buildTheme(Brightness.light).brightness, Brightness.light);
    });
  });
}
