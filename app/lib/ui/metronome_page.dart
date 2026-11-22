import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/models.dart' show CueWord;
import '../state/meter.dart';
import '../state/metronome_controller.dart';
import 'hold_repeat_button.dart';

class MetronomePage extends StatelessWidget {
  const MetronomePage({super.key, required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return Scaffold(
          backgroundColor: Colors.transparent,
          floatingActionButtonLocation: FloatingActionButtonLocation.centerFloat,
          floatingActionButton: FloatingActionButton.extended(
            key: const Key('play-button'),
            heroTag: null, // several pages have floating buttons; no shared hero animation
            onPressed: c.togglePlay,
            icon: Icon(c.playing ? Icons.stop : Icons.play_arrow),
            label: Text(c.playing ? 'Stop' : 'Start'),
          ),
          body: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
                children: [
                  _TempoSection(controller: c),
                  const SizedBox(height: 16),
                  _BeatIndicator(controller: c),
                  const SizedBox(height: 16),
                  _SignatureCard(controller: c),
                  const SizedBox(height: 12),
                  _SubdivisionCard(controller: c),
                  const SizedBox(height: 12),
                  _CountInCard(controller: c),
                  if (c.voiceAvailable || c.cuesAvailable) ...[
                    const SizedBox(height: 12),
                    _VoiceCard(controller: c),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _TempoSection extends StatelessWidget {
  const _TempoSection({required this.controller});
  final MetronomeController controller;

  Future<void> _editBpm(BuildContext context) async {
    final text = TextEditingController(text: '${controller.bpm}');
    final result = await showDialog<int>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Set tempo'),
        content: TextField(
          controller: text,
          autofocus: true,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          decoration:
              const InputDecoration(suffixText: 'BPM', helperText: '$minBpm – $maxBpm'),
          onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(
              onPressed: () => Navigator.pop(ctx, int.tryParse(text.text)),
              child: const Text('Set')),
        ],
      ),
    );
    if (result != null) controller.setBpm(result);
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = controller;
    return Column(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => _editBpm(context),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 4),
            child: Column(
              children: [
                Text('${c.bpm}',
                    key: const Key('bpm-value'),
                    style: t.textTheme.displayLarge
                        ?.copyWith(fontSize: 96, fontWeight: FontWeight.w300, height: 1.05)),
                Text('BPM · ${tempoName(c.bpm)}',
                    style: t.textTheme.titleMedium
                        ?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            HoldRepeatButton(
                icon: Icons.remove, label: 'Slower', onStep: () => c.nudgeBpm(-1)),
            Expanded(
              child: Slider(
                value: c.bpm.toDouble(),
                min: minBpm.toDouble(),
                max: maxBpm.toDouble(),
                divisions: maxBpm - minBpm,
                label: '${c.bpm}',
                onChanged: (v) => c.setBpm(v.round()),
              ),
            ),
            HoldRepeatButton(
                icon: Icons.add, label: 'Faster', onStep: () => c.nudgeBpm(1)),
          ],
        ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          key: const Key('tap-tempo'),
          onPressed: () => c.tapTempo(),
          icon: const Icon(Icons.touch_app_outlined),
          label: const Text('Tap tempo'),
        ),
      ],
    );
  }
}

class _BeatIndicator extends StatelessWidget {
  const _BeatIndicator({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final c = controller;
    final active = c.playing ? c.position.beat : -1;
    final inCountIn = c.playing && c.position.countIn;
    return Semantics(
      label: 'Beat indicator, ${c.num} beats per bar',
      child: Wrap(
        alignment: WrapAlignment.center,
        spacing: 10,
        runSpacing: 10,
        children: [
          for (var i = 0; i < c.num; i++)
            AnimatedContainer(
              duration: const Duration(milliseconds: 60),
              width: i == 0 ? 30 : 22,
              height: i == 0 ? 30 : 22,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: i == active
                    ? (inCountIn ? cs.tertiary : cs.primary)
                    : cs.surfaceContainerHighest,
                border: i == 0 ? Border.all(color: cs.outline, width: 1.5) : null,
              ),
            ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.child, this.trailing});
  final String title;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return Card(
      margin: EdgeInsets.zero,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(children: [
              Expanded(child: Text(title, style: t.textTheme.titleMedium)),
              ?trailing,
            ]),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _SignatureCard extends StatelessWidget {
  const _SignatureCard({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context);
    final options = groupingOptions(c.num, c.den);
    return _Card(
      title: 'Time signature',
      trailing: Text('${c.num}/${c.den}',
          key: const Key('signature-value'), style: t.textTheme.titleLarge),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final (n, d) in meterPresets)
                ChoiceChip(
                  label: Text('$n/$d'),
                  selected: c.num == n && c.den == d,
                  onSelected: (_) => c.setSignature(n, d),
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
                    onPressed: c.num > 1 ? () => c.setNumerator(c.num - 1) : null,
                    icon: const Icon(Icons.remove),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Text('${c.num} beats', style: t.textTheme.titleMedium),
                  ),
                  IconButton.outlined(
                    tooltip: 'More beats',
                    onPressed: c.num < 16 ? () => c.setNumerator(c.num + 1) : null,
                    icon: const Icon(Icons.add),
                  ),
                ],
              ),
              SegmentedButton<int>(
                showSelectedIcon: false,
                segments: [
                  for (final d in allowedDenominators)
                    ButtonSegment(value: d, label: Text('$d')),
                ],
                selected: {c.den},
                onSelectionChanged: (s) => c.setDenominator(s.first),
              ),
            ],
          ),
          if (options.isNotEmpty) ...[
            const SizedBox(height: 12),
            Text('Accent grouping', style: t.textTheme.labelLarge),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              children: [
                ChoiceChip(
                  key: const Key('group-straight'),
                  label: const Text('Straight'),
                  selected: c.groups.isEmpty,
                  onSelected: (_) => c.setGroups(const []),
                ),
                for (final g in options)
                  ChoiceChip(
                    label: Text(groupingLabel(g)),
                    selected: listEquals(g, c.groups),
                    onSelected: (_) => c.setGroups(g),
                  ),
              ],
            ),
          ],
        ],
      ),
    );
  }
}

class _SubdivisionCard extends StatelessWidget {
  const _SubdivisionCard({required this.controller});
  final MetronomeController controller;

  static const _options = [
    (1, 'Off'),
    (2, '♪♪ 2'),
    (3, '3'),
    (4, '4'),
    (6, '6'),
  ];

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return _Card(
      title: 'Subdivision',
      child: Wrap(
        spacing: 8,
        children: [
          for (final (n, label) in _options)
            ChoiceChip(
              label: Text(label),
              selected: c.subdiv == n,
              onSelected: (_) => c.setSubdivision(n),
            ),
        ],
      ),
    );
  }
}

class _CountInCard extends StatelessWidget {
  const _CountInCard({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return _Card(
      title: 'Count-in',
      trailing: Switch(
        key: const Key('count-in-switch'),
        value: c.countInEnabled,
        onChanged: c.setCountInEnabled,
      ),
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 8,
        children: [
          const Text('Bars before starting'),
          SegmentedButton<int>(
            showSelectedIcon: false,
            segments: const [
              ButtonSegment(value: 1, label: Text('1')),
              ButtonSegment(value: 2, label: Text('2')),
              ButtonSegment(value: 4, label: Text('4')),
            ],
            selected: {c.countInBars},
            onSelectionChanged:
                c.countInEnabled ? (s) => c.setCountInBars(s.first) : null,
          ),
        ],
      ),
    );
  }
}

class _VoiceCard extends StatelessWidget {
  const _VoiceCard({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final active = c.voiceEnabled || (c.cuesEnabled && c.cuesAvailable);
    return _Card(
      title: 'Voice',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (c.voiceAvailable)
            SwitchListTile(
              key: const Key('voice-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Count the beats'),
              subtitle: const Text('Says "one, two, three, four…" on every beat'),
              value: c.voiceEnabled,
              onChanged: c.setVoiceEnabled,
            ),
          if (c.cuesAvailable)
            SwitchListTile(
              key: const Key('cues-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Announce song sections'),
              subtitle: const Text('Says "chorus", "break", … just before a section starts'),
              value: c.cuesEnabled,
              onChanged: c.setCuesEnabled,
            ),
          Row(
            children: [
              const SizedBox(width: 64, child: Text('Volume')),
              Expanded(
                child: Slider(
                  key: const Key('voice-volume'),
                  value: c.voiceGain,
                  min: 0,
                  max: 1.5,
                  divisions: 30,
                  onChanged: active ? c.setVoiceGain : null,
                ),
              ),
              IconButton.filledTonal(
                key: const Key('voice-preview'),
                tooltip: 'Hear the voice',
                onPressed: !active
                    ? null
                    : (c.voiceEnabled ? c.previewVoice : () => c.previewCue(CueWord.chorus)),
                icon: const Icon(Icons.record_voice_over),
              ),
            ],
          ),
          if (c.voiceAvailable)
            SwitchListTile(
              key: const Key('click-switch'),
              contentPadding: EdgeInsets.zero,
              title: const Text('Play the click as well'),
              value: !c.clickMuted,
              onChanged: c.voiceEnabled ? (on) => c.setClickMuted(!on) : null,
            ),
        ],
      ),
    );
  }
}
