import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';

import '../state/meter.dart';

/// Time signature presets, beats and denominator, and the accent grouping
/// (Straight by default). Used for the live metronome and for each song section.
class MeterPicker extends StatelessWidget {
  const MeterPicker({
    super.key,
    required this.num,
    required this.den,
    required this.groups,
    required this.onSignature,
    required this.onGroups,
  });

  final int num;
  final int den;
  final List<int> groups;
  final void Function(int num, int den) onSignature;
  final ValueChanged<List<int>> onGroups;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final options = groupingOptions(num, den);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (n, d) in meterPresets)
              ChoiceChip(
                label: Text('$n/$d'),
                selected: num == n && den == d,
                onSelected: (_) => onSignature(n, d),
              ),
          ],
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton.outlined(
                  tooltip: 'Fewer beats',
                  onPressed: num > 1 ? () => onSignature(num - 1, den) : null,
                  icon: const Icon(Icons.remove),
                ),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: Text('$num beats', style: t.textTheme.titleMedium),
                ),
                IconButton.outlined(
                  tooltip: 'More beats',
                  onPressed: num < 16 ? () => onSignature(num + 1, den) : null,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
            SegmentedButton<int>(
              showSelectedIcon: false,
              segments: [
                for (final d in allowedDenominators) ButtonSegment(value: d, label: Text('$d')),
              ],
              selected: {den},
              onSelectionChanged: (s) => onSignature(num, s.first),
            ),
          ],
        ),
        if (options.isNotEmpty) ...[
          const SizedBox(height: 12),
          Text('Accents', style: t.textTheme.labelLarge),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              ChoiceChip(
                key: const Key('group-straight'),
                label: const Text('Straight'),
                selected: groups.isEmpty,
                onSelected: (_) => onGroups(const []),
              ),
              for (final g in options)
                ChoiceChip(
                  label: Text(groupingLabel(g)),
                  selected: listEquals(g, groups),
                  onSelected: (_) => onGroups(g),
                ),
            ],
          ),
          const SizedBox(height: 6),
          Text(
            groups.isEmpty
                ? 'Only the first beat of the bar is accented.'
                : 'The first beat is accented most; each group start a little less.',
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}
