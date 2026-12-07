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

  static const _ink = Color(0xFF0E0606);

  @override
  void paint(Canvas canvas, Size size) {
    final rect = Offset.zero & size;
    final unit = math.min(size.width, size.height); // line weights follow the window size

    // base: slightly lighter at the top, nearly black at the foot
    canvas.drawRect(
      rect,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0xFF1E0D0C), Palette.background, Color(0xFF0E0606)],
          stops: [0, 0.5, 1],
        ).createShader(rect),
    );

    // a red glow low on the right, where the metronome stands (eased: many stops, no banding)
    final glowCentre = Offset(size.width * 0.82, size.height * 0.80);
    final glowRadius = math.max(size.width, size.height * 0.6) * 0.9;
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          colors: [
            for (final k in const [0.0, 0.2, 0.4, 0.6, 0.8, 1.0])
              Palette.red.withValues(alpha: 0.32 * math.pow(1 - k, 2.2).toDouble()),
          ],
          stops: const [0.0, 0.2, 0.4, 0.6, 0.8, 1.0],
        ).createShader(Rect.fromCircle(center: glowCentre, radius: glowRadius)),
    );

    _dialRings(canvas, size, unit);
    _metronomeAt(canvas, size);

    // a soft vignette keeps the eye on the middle and the text readable at the edges
    canvas.drawRect(
      rect,
      Paint()
        ..shader = RadialGradient(
          center: Alignment.center,
          radius: 0.95,
          colors: [
            _ink.withValues(alpha: 0),
            _ink.withValues(alpha: 0),
            _ink.withValues(alpha: 0.38),
          ],
          stops: const [0, 0.55, 1],
        ).createShader(rect),
    );
  }

  /// Faint dial rings with a finely graduated scale (like the tempo knob), bleeding off the
  /// top left corner.
  void _dialRings(Canvas canvas, Size size, double unit) {
    final centre = Offset(size.width * 0.03, size.height * 0.04);
    final base = unit * 0.42;
    final hair = math.max(1.0, unit / 900);
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(
        centre,
        base * (0.5 + i * 0.24),
        Paint()
          ..style = PaintingStyle.stroke
          ..isAntiAlias = true
          ..strokeWidth = hair * (i == 2 ? 1.8 : 1.0)
          ..color = Palette.redTint.withValues(alpha: i == 2 ? 0.24 : 0.15),
      );
    }
    // the scale: a tick every 3 degrees, longer every 15 and 45, a quarter turn shows
    final r0 = base * (0.5 + 2 * 0.24); // sits on the middle ring
    for (var d = 0; d <= 90; d += 3) {
      final a = d * math.pi / 180;
      final major = d % 45 == 0;
      final mid = d % 15 == 0;
      final len = unit * (major ? 0.026 : (mid ? 0.018 : 0.010));
      final dir = Offset(math.cos(a), math.sin(a));
      canvas.drawLine(
        centre + dir * (r0 + hair * 4),
        centre + dir * (r0 + hair * 4 + len),
        Paint()
          ..strokeCap = StrokeCap.round
          ..isAntiAlias = true
          ..strokeWidth = hair * (major ? 2.2 : (mid ? 1.6 : 1.1))
          ..color = Palette.redTint.withValues(alpha: major ? 0.34 : (mid ? 0.26 : 0.18)),
      );
    }
    // a lit arc on the outer ring, like the gauge on the knob
    canvas.drawArc(
      Rect.fromCircle(center: centre, radius: base * (0.5 + 4 * 0.24)),
      math.pi / 2 * 0.47, // from 42 to 88 degrees: clear of the tempo number
      math.pi / 2 * 0.51,
      false,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true
        ..strokeWidth = hair * 3
        ..color = Palette.redBright.withValues(alpha: 0.38),
    );
  }

  /// The metronome, tucked into the lower right corner, tilted and partly off the edge, so it
  /// frames the screen without fighting the controls in the middle.
  void _metronomeAt(Canvas canvas, Size size) {
    final h = math.min(size.height * 0.46, size.width * 0.92);
    final scale = h / 760; // the drawing is about 760 units tall
    canvas.save();
    canvas.translate(size.width * 0.86, size.height * 0.80);
    canvas.rotate(0.08);
    canvas.scale(scale);
    _metronome(canvas, scale);
    canvas.restore();
  }

  static Offset _p(double x, double y) => Offset(x - 512, y - 505);

  /// A polygon with softly rounded corners.
  static Path _rounded(List<Offset> pts, double r) {
    final path = Path();
    final n = pts.length;
    for (var i = 0; i < n; i++) {
      final prev = pts[(i + n - 1) % n], cur = pts[i], next = pts[(i + 1) % n];
      final v1 = prev - cur, v2 = next - cur;
      final rr = math.min(r, math.min(v1.distance, v2.distance) / 2);
      final a = cur + v1 / v1.distance * rr;
      final b = cur + v2 / v2.distance * rr;
      i == 0 ? path.moveTo(a.dx, a.dy) : path.lineTo(a.dx, a.dy);
      path.quadraticBezierTo(cur.dx, cur.dy, b.dx, b.dy);
    }
    return path..close();
  }

  /// The mark in its own units (about 650 wide, 760 tall), centred on the origin; [scale] is
  /// the units-to-pixels factor, so hairlines stay about a pixel wide at any size.
  void _metronome(Canvas canvas, double scale) {
    final hair = 1.2 / scale;
    final body = _rounded([_p(372, 215), _p(652, 215), _p(790, 800), _p(234, 800)], 34);
    final bodyBox = body.getBounds();

    // contact shadow on the surface it stands on
    canvas.drawOval(
      Rect.fromCenter(center: _p(512, 872), width: 760, height: 46),
      Paint()
        ..color = _ink.withValues(alpha: 0.5)
        ..maskFilter = MaskFilter.blur(BlurStyle.normal, 26),
    );

    // the case: lit from the left, darker on the right
    canvas.drawPath(
      body,
      Paint()
        ..isAntiAlias = true
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [
            Palette.red.withValues(alpha: 0.20),
            Palette.red.withValues(alpha: 0.12),
            Palette.red.withValues(alpha: 0.06),
          ],
        ).createShader(bodyBox),
    );
    // a bright edge along the top and left, fading down
    canvas.drawPath(
      body,
      Paint()
        ..style = PaintingStyle.stroke
        ..isAntiAlias = true
        ..strokeWidth = 3.2 / scale
        ..strokeJoin = StrokeJoin.round
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Palette.redTint.withValues(alpha: 0.30),
            Palette.redTint.withValues(alpha: 0.05),
          ],
        ).createShader(bodyBox),
    );

    // the inset face panel
    final face = _rounded([_p(404, 248), _p(620, 248), _p(742, 764), _p(282, 764)], 22);
    canvas.drawPath(face, Paint()..color = _ink.withValues(alpha: 0.30));
    canvas.drawPath(
      face,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = hair
        ..color = Palette.redTint.withValues(alpha: 0.10),
    );

    // the slot the pendulum swings in
    final slot = _rounded([_p(488, 262), _p(536, 262), _p(566, 742), _p(458, 742)], 10);
    canvas.drawPath(
      slot,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.centerLeft,
          end: Alignment.centerRight,
          colors: [_ink.withValues(alpha: 0.78), _ink.withValues(alpha: 0.45)],
        ).createShader(slot.getBounds()),
    );
    // the tempo scale: ticks down both sides of the slot
    for (var i = 0; i <= 12; i++) {
      final y = 300 + i * 36.0;
      final t = (y - 262) / 480;
      final left = 488 + (458 - 488) * t;
      final right = 536 + (566 - 536) * t;
      final long = i % 3 == 0;
      final len = long ? 34.0 : 20.0;
      final tick = Paint()
        ..strokeCap = StrokeCap.round
        ..isAntiAlias = true
        ..strokeWidth = long ? 5.0 : 3.4
        ..color = Palette.redTint.withValues(alpha: long ? 0.20 : 0.13);
      canvas.drawLine(_p(left - 14, y), _p(left - 14 - len, y), tick);
      canvas.drawLine(_p(right + 14, y), _p(right + 14 + len, y), tick);
    }

    // the base
    final foot = RRect.fromRectAndRadius(
      Rect.fromPoints(_p(196, 770), _p(828, 852)),
      const Radius.circular(38),
    );
    canvas.drawRRect(
      foot,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Palette.red.withValues(alpha: 0.22),
            Palette.red.withValues(alpha: 0.08),
          ],
        ).createShader(foot.outerRect),
    );
    canvas.drawRRect(
      foot.deflate(1.5 / scale),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 / scale
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Palette.redTint.withValues(alpha: 0.26),
            Palette.redTint.withValues(alpha: 0.02),
          ],
        ).createShader(foot.outerRect),
    );

    // the pendulum: an arm that thins towards the tip, with its sliding weight
    const ang = 22 * math.pi / 180; // leaning to the right, away from the controls
    final pivot = _p(512, 735);
    final dir = Offset(math.sin(ang), -math.cos(ang));
    final tip = pivot + dir * 640;
    final side = Offset(math.cos(ang), math.sin(ang));
    final arm = Path()
      ..moveTo((pivot + side * 14).dx, (pivot + side * 14).dy)
      ..lineTo((tip + side * 7).dx, (tip + side * 7).dy)
      ..lineTo((tip - side * 7).dx, (tip - side * 7).dy)
      ..lineTo((pivot - side * 14).dx, (pivot - side * 14).dy)
      ..close();
    canvas.drawPath(arm, Paint()..color = Palette.redTint.withValues(alpha: 0.17)..isAntiAlias = true);
    canvas.drawLine(
      pivot + side * 4 + dir * 30,
      tip + side * 2,
      Paint()
        ..strokeWidth = 3 / scale
        ..strokeCap = StrokeCap.round
        ..color = Palette.redTint.withValues(alpha: 0.18),
    );

    final w = pivot + dir * 330;
    canvas.save();
    canvas.translate(w.dx, w.dy);
    canvas.rotate(ang);
    final weight = RRect.fromRectAndRadius(
      const Rect.fromLTRB(-54, -44, 54, 44),
      const Radius.circular(18),
    );
    canvas.drawRRect(
      weight,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0x38FF8D79), Color(0x1AFF8D79)],
        ).createShader(weight.outerRect),
    );
    canvas.drawRRect(
      weight.deflate(1.5 / scale),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2.4 / scale
        ..color = Palette.redTint.withValues(alpha: 0.22),
    );
    for (final y in const [-16.0, 0.0, 16.0]) {
      canvas.drawLine(
        Offset(-32, y),
        Offset(32, y),
        Paint()
          ..strokeCap = StrokeCap.round
          ..strokeWidth = 3 / scale
          ..color = _ink.withValues(alpha: 0.35),
      );
    }
    canvas.restore();

    // the pivot
    canvas.drawCircle(pivot, 48, Paint()..color = Palette.redTint.withValues(alpha: 0.16));
    canvas.drawCircle(
      pivot,
      48,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 3 / scale
        ..color = Palette.redTint.withValues(alpha: 0.26),
    );
    canvas.drawCircle(pivot, 15, Paint()..color = _ink.withValues(alpha: 0.5));
  }

  @override
  bool shouldRepaint(_BackdropPainter old) => false;
}

/// A page route whose page sits on the backdrop (the page's own Scaffold is transparent).
Route<T> backdropRoute<T>(WidgetBuilder builder) => MaterialPageRoute<T>(
  builder: (context) => AppBackdrop(child: builder(context)),
);
