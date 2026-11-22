import 'package:flutter/material.dart';

import '../songs/song.dart';
import '../theme/app_theme.dart';

/// A bar showing a song's sections side by side, each as wide as it has bars
/// (a 24-bar solo is six times wider than a 4-bar intro) in its own colour.
class SectionStrip extends StatelessWidget {
  const SectionStrip({
    super.key,
    required this.song,
    this.height = 8,
    this.showNumbers = false,
    this.activeIndex = -1,
  });

  final Song song;
  final double height;

  /// Draw the section number inside each segment (needs a taller strip).
  final bool showNumbers;

  /// The section being played right now, outlined; -1 for none.
  final int activeIndex;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    if (song.sections.isEmpty) {
      return Container(
        height: height,
        decoration: BoxDecoration(
          color: t.colorScheme.outlineVariant,
          borderRadius: BorderRadius.circular(height / 2),
        ),
      );
    }
    final r = Radius.circular(height / 2 > 10 ? 10 : height / 2);
    final n = song.sections.length;
    final colors = sectionColorIndexes(song.sections);
    return Semantics(
      label: 'Sections: ${[
        for (var i = 0; i < n; i++)
          '${song.sections[i].name.isEmpty ? 'section ${i + 1}' : song.sections[i].name} ${song.sections[i].bars} bars'
      ].join(', ')}',
      excludeSemantics: true,
      child: SizedBox(
        height: height,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch, // segments fill the strip's height
          children: [
            for (var i = 0; i < n; i++) ...[
              if (i > 0) const SizedBox(width: 3),
              Expanded(
                flex: song.sections[i].bars,
                child: DecoratedBox(
                  key: Key('strip-$i'),
                  decoration: BoxDecoration(
                    color: Palette.section(colors[i]),
                    borderRadius: BorderRadius.horizontal(
                      left: i == 0 ? r : const Radius.circular(2),
                      right: i == n - 1 ? r : const Radius.circular(2),
                    ),
                    border: i == activeIndex
                        ? Border.all(color: t.colorScheme.onSurface, width: 2)
                        : null,
                  ),
                  child: showNumbers
                      ? Center(
                          child: Text('${i + 1}',
                              overflow: TextOverflow.clip,
                              softWrap: false,
                              style: t.textTheme.labelMedium?.copyWith(
                                  color: Palette.background, fontWeight: FontWeight.w500)),
                        )
                      : null,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
