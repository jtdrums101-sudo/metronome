import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// The app's backdrop: a deep maroon-black gradient, a soft red glow, a faded metronome
/// and a few faint dial rings. It is one static layer behind the content (it takes no
/// touches and never repaints), kept dim enough that text stays easy to read.
class AppBackdrop extends StatelessWidget {
  const AppBackdrop({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Stack(
      fit: StackFit.expand,
      children: [
        const Positioned.fill(
          child: IgnorePointer(
            child: RepaintBoundary(
              child: CustomPaint(
                key: Key('app-backdrop'),
                painter: _BackdropPainter(),
              ),
            ),
          ),
        ),
        child,
      ],
    );
  }
}

class _BackdropPainter extends CustomPainter {
  const _BackdropPainter();

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;

    // base: slightly lighter at the top, nearly black at the foot
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1C0C0B), Palette.background, Color(0xFF0E0606)],
          stops: [0, 0.5, 1],
        ).createShader(rect),
    );

    // a red glow low on the right, where the metronome stands
    final glowCentre = Offset(size.width * 0.82, size.height * 0.80);
    final glowRadius = math.max(size.width, size.height * 0.6) * 0.9;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            Palette.red.withValues(alpha: 0.30),
            Palette.red.withValues(alpha: 0),
          ],
        ).createShader(Rect.fromCircle(center: glowCentre, radius: glowRadius)),
    );

    // faint dial rings, echoing the tempo knob, bleeding off the top left corner
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2
      ..color = Palette.redTint.withValues(alpha: 0.07);
    final ringCentre = Offset(size.width * 0.04, size.height * 0.05);
    final base = math.min(size.width, size.height) * 0.42;
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(ringCentre, base * (0.55 + i * 0.28), ring);
    }
    // tick marks on the outer ring
    final outer = base * (0.55 + 3 * 0.28);
    final tick = Paint()
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 1.4
      ..color = Palette.redTint.withValues(alpha: 0.09);
    for (var i = 0; i <= 18; i++) {
      final a = i * math.pi / 2 / 18; // a quarter turn, the part that shows
      final len = i % 3 == 0 ? 14.0 : 8.0;
      final d = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        ringCentre + d * (outer + 6),
        ringCentre + d * (outer + 6 + len),
        tick,
      );
    }

    // the metronome: tucked into the lower right corner, tilted, partly off the edge, so it
    // frames the screen without fighting the controls in the middle
    final h = math.min(size.height * 0.44, size.width * 0.92);
    final scale = h / 760; // the drawing is about 760 units tall
    canvas.save();
    canvas.translate(size.width * 0.86, size.height * 0.80);
    canvas.rotate(0.08);
    canvas.scale(scale);
    _metronome(canvas);
    canvas.restore();
  }

  /// The mark, in its own units (about 650 wide, 760 tall), centred on the origin.
  void _metronome(Canvas canvas) {
    Offset p(double x, double y) => Offset(x - 512, y - 505);
    final body = Path()
      ..moveTo(p(372, 215).dx, p(372, 215).dy)
      ..lineTo(p(652, 215).dx, p(652, 215).dy)
      ..lineTo(p(790, 800).dx, p(790, 800).dy)
      ..lineTo(p(234, 800).dx, p(234, 800).dy)
      ..close();
    final fill = Paint()
      ..color = Palette.red.withValues(alpha: 0.11)
      ..style = PaintingStyle.fill;
    final soft = Paint()
      ..color = Palette.red.withValues(alpha: 0.11)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 44
      ..strokeJoin = StrokeJoin.round; // rounds the corners
    canvas.drawPath(body, fill);
    canvas.drawPath(body, soft);
    // the slot the pendulum swings in
    final slot = Path()
      ..moveTo(p(488, 260).dx, p(488, 260).dy)
      ..lineTo(p(536, 260).dx, p(536, 260).dy)
      ..lineTo(p(566, 740).dx, p(566, 740).dy)
      ..lineTo(p(458, 740).dx, p(458, 740).dy)
      ..close();
    canvas.drawPath(
      slot,
      Paint()..color = const Color(0xFF0E0606).withValues(alpha: 0.55),
    );
    // the base
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromPoints(p(196, 770), p(828, 850)),
        const Radius.circular(36),
      ),
      fill,
    );
    // the pendulum and its weight
    final px = p(512, 735);
    const ang =
        22 * math.pi / 180; // leaning to the right, away from the controls
    final tip = px + Offset(math.sin(ang), -math.cos(ang)) * 640;
    canvas.drawLine(
      px,
      tip,
      Paint()
        ..color = Palette.redTint.withValues(alpha: 0.16)
        ..strokeWidth = 40
        ..strokeCap = StrokeCap.round,
    );
    final w = px + Offset(math.sin(ang), -math.cos(ang)) * 330;
    canvas.save();
    canvas.translate(w.dx, w.dy);
    canvas.rotate(ang);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        const Rect.fromLTRB(-76, -64, 76, 64),
        const Radius.circular(24),
      ),
      Paint()..color = Palette.redTint.withValues(alpha: 0.15),
    );
    canvas.restore();
    canvas.drawCircle(
      px,
      46,
      Paint()..color = Palette.redTint.withValues(alpha: 0.18),
    );
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}

/// A page route whose page sits on the backdrop (the page's own Scaffold is transparent).
Route<T> backdropRoute<T>(WidgetBuilder builder) => MaterialPageRoute<T>(
  builder: (context) => AppBackdrop(child: builder(context)),
);
