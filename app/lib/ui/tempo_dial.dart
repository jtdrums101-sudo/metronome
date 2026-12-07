import 'dart:math' as math;

import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/metronome_controller.dart' show minBpm, maxBpm;
import '../theme/app_theme.dart';

/// A rotary tempo control that behaves like a real knob: turn it clockwise to speed up,
/// anticlockwise to slow down. It only reacts to movement, so grabbing it anywhere
/// changes nothing until you turn. The full range takes [turnsEndToEnd] turns.
class TempoDial extends StatefulWidget {
  const TempoDial({
    super.key,
    required this.bpm,
    required this.onChanged,
    required this.center,
    this.onCenterTap,
    this.size = 240,
  });

  final int bpm;
  final ValueChanged<int> onChanged;

  /// What sits in the middle of the knob (for example the Start button). It is only
  /// drawn: a tap on it calls [onCenterTap], and it never turns the knob.
  final Widget center;

  /// A tap on the middle of the knob.
  final VoidCallback? onCenterTap;
  final double size;

  /// Full turns of the knob from the slowest to the fastest tempo.
  static const turnsEndToEnd = 3.0;

  /// Tempo change per degree of turning (about 0.26 BPM).
  static const bpmPerDegree = (maxBpm - minBpm) / (turnsEndToEnd * 360);

  /// The gauge arc inside the knob sweeps this far (gap at the bottom).
  static const sweepDegrees = 270.0;

  /// Gauge position in degrees from 12 o'clock: -135 (slowest) .. +135 (fastest).
  static double angleForBpm(num bpm) =>
      -sweepDegrees / 2 + (bpm - minBpm) / (maxBpm - minBpm) * sweepDegrees;

  /// The tempo after turning the knob by [degrees] (clockwise positive) from
  /// [startBpm]. Stops at the ends: turning on past them does not wind anything up.
  static double bpmAfterTurn(double startBpm, double degrees) =>
      (startBpm + degrees * bpmPerDegree).clamp(minBpm.toDouble(), maxBpm.toDouble());

  @override
  State<TempoDial> createState() => _TempoDialState();
}

class _TempoDialState extends State<TempoDial> {
  /// Exact tempo while turning, so slow turns still add up between whole BPMs.
  double? _drag;
  int _lastSent = 0;

  double get _shown => _drag ?? widget.bpm.toDouble();

  void _set(int v) {
    final n = v.clamp(minBpm, maxBpm);
    if (n != widget.bpm) widget.onChanged(n);
  }

  void _grab() {
    _drag = widget.bpm.toDouble();
    _lastSent = widget.bpm;
  }

  void _turn(double degrees) {
    final v = TempoDial.bpmAfterTurn(_drag ?? widget.bpm.toDouble(), degrees);
    setState(() => _drag = v);
    final n = v.round();
    if (n != _lastSent) {
      _lastSent = n;
      widget.onChanged(n);
    }
  }

  void _release() => setState(() => _drag = null);

  /// Mouse wheel over the dial: scroll up = faster, down = slower, 1 BPM per notch
  /// (a notch is 100 px; a smooth touchpad adds up to the same).
  double _wheel = 0;

  /// Tempo after the wheel events of this frame (several can arrive before a rebuild).
  int? _wheelTarget;

  void _onWheel(PointerSignalEvent e) {
    if (e is! PointerScrollEvent || e.scrollDelta.dy == 0) return;
    // claim the wheel so a scrolling page behind the dial does not move as well
    GestureBinding.instance.pointerSignalResolver.register(e, (_) {
      _wheel -= e.scrollDelta.dy;
      final steps = (_wheel / 100).truncate();
      if (steps == 0) return;
      _wheel -= steps * 100;
      final n = ((_wheelTarget ?? widget.bpm) + steps).clamp(minBpm, maxBpm);
      _wheelTarget = n;
      _set(n);
    });
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final bpm = widget.bpm;
    final size = widget.size;
    _wheelTarget = null;
    return Semantics(
      slider: true,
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
        child: Listener(
          onPointerSignal: _onWheel,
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
              onGrab: _grab,
              onTurn: _turn,
              onRelease: _release,
              onCenterTap: widget.onCenterTap,
              child: CustomPaint(
                painter: _DialPainter(value: _shown, scheme: t.colorScheme),
                child: Center(child: widget.center),
              ),
            ),
          ),
        ),
        ),
      ),
    );
  }
}

/// Reads raw touches and turns finger movement around the centre into rotation. Where
/// you grab the knob does not matter; a quick tap on the number in the middle calls
/// [onCenterTap].
class _DialTouch extends StatefulWidget {
  const _DialTouch({
    required this.size,
    required this.onGrab,
    required this.onTurn,
    required this.onRelease,
    required this.onCenterTap,
    required this.child,
  });
  final double size;
  final VoidCallback onGrab;
  final ValueChanged<double> onTurn;
  final VoidCallback onRelease;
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
  double? _lastAngle; // radians, clockwise from 12 o'clock

  Offset get _centre => Offset(widget.size / 2, widget.size / 2);

  bool _inCenter(Offset p) => (p - _centre).distance < widget.size * 0.26;

  double? _angle(Offset p) {
    final d = p - _centre;
    if (d.distance < widget.size * 0.08) return null; // too close to the axis to tell
    return math.atan2(d.dx, -d.dy);
  }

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
        _lastAngle = _fromCenter ? null : _angle(e.localPosition);
        if (!_fromCenter) widget.onGrab(); // grabbing changes nothing by itself
      },
      onPointerMove: (e) {
        if (e.pointer != _pointer) return;
        if ((e.localPosition - _down).distance > 12) _moved = true;
        if (_fromCenter) return;
        final a = _angle(e.localPosition);
        if (a == null) return;
        final last = _lastAngle;
        _lastAngle = a;
        if (last == null) return;
        var delta = a - last;
        if (delta > math.pi) delta -= 2 * math.pi; // crossed 12 o'clock
        if (delta < -math.pi) delta += 2 * math.pi;
        widget.onTurn(delta * 180 / math.pi);
      },
      onPointerUp: (e) {
        if (e.pointer != _pointer) return;
        _pointer = null;
        if (_fromCenter) {
          if (!_moved) widget.onCenterTap?.call();
        } else {
          widget.onRelease();
        }
      },
      onPointerCancel: (e) {
        if (e.pointer != _pointer) return;
        _pointer = null;
        if (!_fromCenter) widget.onRelease();
      },
      child: widget.child,
    );
  }
}

class _DialPainter extends CustomPainter {
  _DialPainter({required this.value, required this.scheme});

  /// Tempo, fractional while turning so the ticks move smoothly.
  final double value;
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

    // The scale turns with the knob (1:1 with the finger). Marks for higher tempos sit
    // anticlockwise of the pointer, so turning clockwise brings them round.
    final tick = Paint()..strokeCap = StrokeCap.round;
    for (var b = minBpm; b <= maxBpm; b += 5) {
      final a = -(b - value) / TempoDial.bpmPerDegree;
      if (a.abs() > 180) continue; // each mark once: the scale simply ends at the limits
      final major = b % 50 == 0;
      final mid = b % 10 == 0;
      tick
        ..color = major
            ? scheme.outline
            : Color.lerp(scheme.outlineVariant, scheme.outline, 0.45)!
        ..strokeWidth = (major ? 2.2 : (mid ? 1.5 : 1.0)) * s;
      canvas.drawLine(pt(66, a), pt(major ? 77 : (mid ? 73 : 70), a), tick);
    }
    // the fixed pointer
    canvas.drawLine(
        pt(62, 0),
        pt(79, 0),
        Paint()
          ..color = Palette.redTint
          ..strokeWidth = 3 * s
          ..strokeCap = StrokeCap.round);

    canvas.drawCircle(c, 58 * s, Paint()..color = scheme.surfaceContainer);
    canvas.drawCircle(
        c, 58 * s, Paint()..color = scheme.outlineVariant..style = PaintingStyle.stroke..strokeWidth = s);

    // gauge: where the tempo lies between the slowest and the fastest
    final rect = Rect.fromCircle(center: c, radius: 50 * s);
    const start = (-TempoDial.sweepDegrees / 2 - 90) * math.pi / 180;
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 5 * s;
    canvas.drawArc(rect, start, TempoDial.sweepDegrees * math.pi / 180, false,
        track..color = scheme.outlineVariant);
    final sweep = (TempoDial.angleForBpm(value) + TempoDial.sweepDegrees / 2) * math.pi / 180;
    if (sweep > 0) canvas.drawArc(rect, start, sweep, false, track..color = Palette.redBright);
  }

  @override
  bool shouldRepaint(_DialPainter old) => old.value != value || old.scheme != scheme;
}
