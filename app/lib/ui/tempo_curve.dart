import 'package:flutter/material.dart';

import '../analysis/tempo_plan.dart';
import '../theme/app_theme.dart';

/// The tempo of every bar as a line, with the sections behind it: where the song speeds up,
/// slows down or holds steady, and where each section starts.
class TempoCurve extends StatelessWidget {
  const TempoCurve({super.key, required this.plan, this.height = 150});
  final TempoPlan plan;
  final double height;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: 'Tempo curve: ${plan.minBpm.round()} to ${plan.maxBpm.round()} BPM over ${plan.bars} bars, '
          '${plan.sections.length} sections',
      child: SizedBox(
        height: height,
        width: double.infinity,
        child: CustomPaint(
          painter: _CurvePainter(plan, Theme.of(context).textTheme.labelSmall!.copyWith(color: Palette.textMuted)),
        ),
      ),
    );
  }
}

class _CurvePainter extends CustomPainter {
  _CurvePainter(this.plan, this.label);
  final TempoPlan plan;
  final TextStyle label;

  @override
  void paint(Canvas canvas, Size size) {
    if (plan.bars < 2) return;
    const left = 34.0, bottom = 16.0, top = 6.0;
    final w = size.width - left, h = size.height - bottom - top;
    var lo = plan.minBpm, hi = plan.maxBpm;
    if (hi - lo < 6) {
      final mid = (hi + lo) / 2;
      lo = mid - 3;
      hi = mid + 3;
    }
    final pad = (hi - lo) * 0.12;
    lo -= pad;
    hi += pad;
    double x(double bar) => left + w * bar / plan.bars;
    double y(double bpm) => top + h * (1 - (bpm - lo) / (hi - lo));

    // section bands
    for (var i = 0; i < plan.sections.length; i++) {
      final s = plan.sections[i];
      final r = Rect.fromLTRB(x(s.firstBar.toDouble()), top, x((s.firstBar + s.bars).toDouble()), top + h);
      canvas.drawRect(r, Paint()..color = i.isEven ? Palette.card : Palette.raised);
      if (i > 0) {
        canvas.drawLine(r.topLeft, r.bottomLeft, Paint()..color = Palette.border..strokeWidth = 1);
      }
    }
    // each bar's measured tempo
    final dots = Paint()..color = Palette.sand.withValues(alpha: 0.7);
    for (var i = 0; i < plan.barBpm.length; i++) {
      canvas.drawCircle(Offset(x(i + 0.5), y(plan.barBpm[i])), 1.8, dots);
    }
    // what the song will play: a steady stretch or a glide per section
    final line = Paint()
      ..color = Palette.redTint
      ..strokeWidth = 2.5
      ..strokeCap = StrokeCap.round;
    for (final s in plan.sections) {
      canvas.drawLine(Offset(x(s.firstBar.toDouble()), y(s.bpmStart)), Offset(x((s.firstBar + s.bars).toDouble()), y(s.bpmEnd)), line);
    }
    // scale
    void text(String t, Offset o, {bool right = false}) {
      final tp = TextPainter(text: TextSpan(text: t, style: label), textDirection: TextDirection.ltr)..layout();
      tp.paint(canvas, right ? Offset(o.dx - tp.width, o.dy) : o);
    }

    text('${plan.maxBpm.round()}', Offset(left - 6, top - 2), right: true);
    text('${plan.minBpm.round()}', Offset(left - 6, top + h - 10), right: true);
    text('bar 1', Offset(left, size.height - 12));
    text('${plan.bars}', Offset(size.width, size.height - 12), right: true);
  }

  @override
  bool shouldRepaint(_CurvePainter old) => old.plan != plan;
}
