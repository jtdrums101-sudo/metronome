import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/metronome_controller.dart' show minBpm, maxBpm;
import '../theme/app_theme.dart';

/// A rotary tempo control: drag around the ring (or tap it) to set the BPM.
/// The dial sweeps 270 degrees, with the gap at the bottom.
class TempoDial extends StatelessWidget {
  const TempoDial({
    super.key,
    required this.bpm,
    required this.onChanged,
    this.onCenterTap,
    this.size = 240,
  });

  final int bpm;
  final ValueChanged<int> onChanged;

  /// Tapping the number in the middle (e.g. to type a tempo).
  final VoidCallback? onCenterTap;
  final double size;

  static const sweepDegrees = 270.0;

  /// Angle in degrees measured clockwise from 12 o'clock: -135 (min) .. +135 (max).
  static double angleForBpm(int bpm) =>
      -sweepDegrees / 2 + (bpm - minBpm) / (maxBpm - minBpm) * sweepDegrees;

  static int bpmForAngle(double degrees) {
    final a = degrees.clamp(-sweepDegrees / 2, sweepDegrees / 2);
    return (minBpm + (a + sweepDegrees / 2) / sweepDegrees * (maxBpm - minBpm)).round();
  }

  /// Turns a touch position into a tempo. In the gap at the bottom the dial holds
  /// the nearer end, so dragging across it never jumps from fastest to slowest.
  int bpmAt(Offset local) {
    final c = Offset(size / 2, size / 2);
    final d = local - c;
    if (d.distance < 1) return bpm;
    final deg = math.atan2(d.dx, -d.dy) * 180 / math.pi; // 0 = up, clockwise positive
    if (deg.abs() > sweepDegrees / 2) {
      return bpm >= (minBpm + maxBpm) / 2 ? maxBpm : minBpm;
    }
    return bpmForAngle(deg);
  }

  void _set(int v) {
    final n = v.clamp(minBpm, maxBpm);
    if (n != bpm) onChanged(n);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Semantics(
      slider: true,
      excludeSemantics: true, // announce as one slider, not as loose number text
      label: 'Tempo',
      value: '$bpm BPM',
      increasedValue: '${(bpm + 1).clamp(minBpm, maxBpm)} BPM',
      decreasedValue: '${(bpm - 1).clamp(minBpm, maxBpm)} BPM',
      onIncrease: () => _set(bpm + 1),
      onDecrease: () => _set(bpm - 1),
      child: Focus(
        onKeyEvent: (_, e) {
          if (e is! KeyDownEvent && e is! KeyRepeatEvent) return KeyEventResult.ignored;
          final k = e.logicalKey;
          if (k == LogicalKeyboardKey.arrowUp || k == LogicalKeyboardKey.arrowRight) {
            _set(bpm + 1);
            return KeyEventResult.handled;
          }
          if (k == LogicalKeyboardKey.arrowDown || k == LogicalKeyboardKey.arrowLeft) {
            _set(bpm - 1);
            return KeyEventResult.handled;
          }
          return KeyEventResult.ignored;
        },
        child: SizedBox(
          width: size,
          height: size,
          // The dial claims every touch on it at once. Otherwise the page's scrolling
          // wins any drag that starts even slightly vertical, and the dial seems to
          // need a perfectly sideways swipe to grab.
          child: RawGestureDetector(
            gestures: {
              EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
                EagerGestureRecognizer.new,
                (_) {},
              ),
            },
            child: _DialTouch(
              size: size,
              onPoint: (p) => _set(bpmAt(p)),
              onCenterTap: onCenterTap,
              child: CustomPaint(
                painter: _DialPainter(bpm: bpm, scheme: t.colorScheme),
                child: Center(
                  child: SizedBox(
                    width: size * 0.5,
                    height: size * 0.4,
                    // Scales down rather than wrapping, whatever the font or text size.
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text('$bpm',
                              key: const Key('dial-bpm'),
                              softWrap: false,
                              style: t.textTheme.displayMedium?.copyWith(
                                  fontSize: size * 0.22, fontWeight: FontWeight.w400, height: 1.05)),
                          Text('BPM',
                              style: t.textTheme.labelMedium?.copyWith(
                                  color: t.colorScheme.onSurfaceVariant, letterSpacing: 1)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Reads raw touches: on the ring a touch sets the tempo straight away and follows the
/// finger; a quick tap on the number in the middle calls [onCenterTap] instead.
class _DialTouch extends StatefulWidget {
  const _DialTouch({
    required this.size,
    required this.onPoint,
    required this.onCenterTap,
    required this.child,
  });
  final double size;
  final ValueChanged<Offset> onPoint;
  final VoidCallback? onCenterTap;
  final Widget child;

  @override
  State<_DialTouch> createState() => _DialTouchState();
}

class _DialTouchState extends State<_DialTouch> {
  int? _pointer;
  bool _fromCenter = false;
  Offset _down = Offset.zero;
  bool _moved = false;

  bool _inCenter(Offset p) =>
      (p - Offset(widget.size / 2, widget.size / 2)).distance < widget.size * 0.26;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.opaque,
      onPointerDown: (e) {
        if (_pointer != null) return;
        _pointer = e.pointer;
        _down = e.localPosition;
        _moved = false;
        _fromCenter = _inCenter(e.localPosition);
        if (!_fromCenter) widget.onPoint(e.localPosition);
      },
      onPointerMove: (e) {
        if (e.pointer != _pointer) return;
        if ((e.localPosition - _down).distance > 12) _moved = true;
        if (!_fromCenter) widget.onPoint(e.localPosition);
      },
      onPointerUp: (e) {
        if (e.pointer != _pointer) return;
        _pointer = null;
        if (_fromCenter && !_moved) widget.onCenterTap?.call();
      },
      onPointerCancel: (e) {
        if (e.pointer == _pointer) _pointer = null;
      },
      child: widget.child,
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.bpm, required this.scheme});
  final int bpm;
  final ColorScheme scheme;

  // viewBox of 160 units, so every proportion matches the mockups.
  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 160;
    final c = size.center(Offset.zero);
    Offset pt(double r, double deg) {
      final a = deg * math.pi / 180;
      return c + Offset(r * math.sin(a) * s, -r * math.cos(a) * s);
    }

    final tick = Paint()..color = scheme.outlineVariant..strokeCap = StrokeCap.round;
    for (var b = minBpm; b <= maxBpm; b += 10) {
      final a = TempoDial.angleForBpm(b);
      final major = b % 50 == 0;
      tick.strokeWidth = (major ? 1.8 : 1.2) * s;
      canvas.drawLine(pt(68, a), pt(major ? 76 : 72, a), tick);
    }

    canvas.drawCircle(c, 58 * s, Paint()..color = scheme.surfaceContainer);
    canvas.drawCircle(
        c, 58 * s, Paint()..color = scheme.outlineVariant..style = PaintingStyle.stroke..strokeWidth = s);

    final rect = Rect.fromCircle(center: c, radius: 50 * s);
    const start = (-TempoDial.sweepDegrees / 2 - 90) * math.pi / 180;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5 * s;
    canvas.drawArc(rect, start, TempoDial.sweepDegrees * math.pi / 180, false,
        track..color = scheme.outlineVariant);
    final current = TempoDial.angleForBpm(bpm);
    final sweep = (current + TempoDial.sweepDegrees / 2) * math.pi / 180;
    if (sweep > 0) canvas.drawArc(rect, start, sweep, false, track..color = Palette.redBright);

    final h = pt(50, current);
    canvas.drawCircle(h, 8 * s, Paint()..color = Palette.redTint);
    canvas.drawCircle(h, 3 * s, Paint()..color = scheme.surface);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.bpm != bpm || old.scheme != scheme;
}
