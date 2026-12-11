import 'package:flutter/material.dart';

import '../drums/drum.dart';
import '../drums/groove.dart';
import '../theme/app_theme.dart';

/// The next strength when a step is tapped: off, normal, loud, soft, then off again.
int nextHit(int v) => switch (v) {
      hitOff => hitNormal,
      hitNormal => hitLoud,
      hitLoud => hitSoft,
      _ => hitOff,
    };

/// A drum step grid: one row per drum, one cell per step. Tap a cell to cycle off, normal,
/// loud and soft. Beats are marked above the grid; [playingStep] lights the current column.
class GrooveGrid extends StatefulWidget {
  const GrooveGrid({
    super.key,
    required this.groove,
    required this.onChanged,
    this.onPreview,
    this.playingStep,
  });

  final Groove groove;
  final ValueChanged<Groove> onChanged;

  /// Called with the drum and its new strength when a step is switched on, to hear it.
  final void Function(Drum drum, int strength)? onPreview;
  final int? playingStep;

  @override
  State<GrooveGrid> createState() => _GrooveGridState();
}

class _GrooveGridState extends State<GrooveGrid> {
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final g = widget.groove;
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final drums = [
      for (final d in Drum.values)
        if (_all || d.common || g.hits.containsKey(d)) d
    ];
    const labelW = 76.0;
    return LayoutBuilder(builder: (context, box) {
      final fit = (box.maxWidth - labelW - 8) / g.steps;
      final cell = fit.clamp(24.0, 44.0);
      final gridW = cell * g.steps;
      Widget row(Drum d) => SizedBox(
            height: cell + 4,
            child: Row(children: [
              for (var i = 0; i < g.steps; i++) _cell(context, d, i, cell, g),
            ]),
          );
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: labelW,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const SizedBox(height: 22),
                    for (final d in drums)
                      SizedBox(
                        height: cell + 4,
                        child: Align(
                          alignment: Alignment.centerLeft,
                          child: Text(d.label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
                        ),
                      ),
                  ],
                ),
              ),
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: SizedBox(
                    width: gridW,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: 22,
                          child: Row(children: [
                            for (var i = 0; i < g.steps; i++)
                              SizedBox(
                                width: cell,
                                child: i % g.stepsPerBeat == 0
                                    ? Text('${i ~/ g.stepsPerBeat + 1}',
                                        style: t.textTheme.labelMedium?.copyWith(color: cs.outline))
                                    : null,
                              ),
                          ]),
                        ),
                        for (final d in drums) row(d),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
          TextButton.icon(
            key: const Key('grid-more-drums'),
            onPressed: () => setState(() => _all = !_all),
            icon: Icon(_all ? Icons.expand_less : Icons.expand_more),
            label: Text(_all ? 'Fewer drums' : 'More drums (toms, cymbals)'),
          ),
        ],
      );
    });
  }

  Widget _cell(BuildContext context, Drum d, int step, double size, Groove g) {
    final cs = Theme.of(context).colorScheme;
    final v = g.hit(d, step);
    final onBeat = step % g.stepsPerBeat == 0;
    final playing = widget.playingStep == step;
    final color = switch (v) {
      hitSoft => Palette.red.withValues(alpha: 0.45),
      hitNormal => Palette.red,
      hitLoud => Palette.redBright,
      _ => onBeat ? cs.surfaceContainerHighest : cs.surfaceContainerHigh,
    };
    return Semantics(
      label: '${d.label}, step ${step + 1}, ${switch (v) {
        hitSoft => 'soft',
        hitNormal => 'normal',
        hitLoud => 'loud',
        _ => 'off',
      }}',
      button: true,
      child: SizedBox(
       width: size,
       height: size + 4,
       child: GestureDetector(
        key: Key('cell-${d.name}-$step'),
        behavior: HitTestBehavior.opaque,
        onTap: () {
          final n = nextHit(v);
          widget.onChanged(g.withHit(d, step, n));
          if (n > 0) widget.onPreview?.call(d, n);
        },
        child: Padding(
          padding: const EdgeInsets.all(2),
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: color,
              borderRadius: BorderRadius.circular(5),
              border: playing ? Border.all(color: cs.onSurface, width: 1.5) : null,
            ),
          ),
        ),
       ),
      ),
    );
  }
}
