import 'package:flutter/foundation.dart' show listEquals;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../engine/models.dart' show CueWord;
import '../state/meter.dart';
import '../state/metronome_controller.dart';
import 'hold_repeat_button.dart';
import 'tempo_dial.dart';

/// Below this width the phone layout (dial + settings tiles) is used.
const phoneBreakpoint = 700.0;

/// At least this wide the settings sit beside the tempo instead of below it.
const twoColumnBreakpoint = 900.0;

Future<void> editTempo(BuildContext context, MetronomeController controller) async {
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
        decoration: const InputDecoration(suffixText: 'BPM', helperText: '$minBpm – $maxBpm'),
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

class MetronomePage extends StatelessWidget {
  const MetronomePage({super.key, required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: controller,
      builder: (context, _) {
        final c = controller;
        return LayoutBuilder(builder: (context, box) {
          final phone = box.maxWidth < phoneBreakpoint;
          return Scaffold(
            backgroundColor: Colors.transparent,
            body: phone
                ? _PhoneBody(controller: c, height: box.maxHeight)
                : _WideBody(controller: c, twoColumns: box.maxWidth >= twoColumnBreakpoint),
            bottomNavigationBar: _StartBar(controller: c, wide: !phone),
          );
        });
      },
    );
  }
}

/// Start / Stop. Sits in the layout (never floats over the settings).
class _StartBar extends StatelessWidget {
  const _StartBar({required this.controller, required this.wide});
  final MetronomeController controller;
  final bool wide;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: BoxConstraints(maxWidth: wide ? 560 : double.infinity),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                key: const Key('play-button'),
                onPressed: c.togglePlay,
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(54)),
                icon: Icon(c.playing ? Icons.stop : Icons.play_arrow),
                label: Text(c.playing ? 'Stop' : 'Start'),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------- phone layout

class _PhoneBody extends StatelessWidget {
  const _PhoneBody({required this.controller, required this.height});
  final MetronomeController controller;
  final double height;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context);
    final width = MediaQuery.sizeOf(context).width;
    // Big on a tall phone, smaller (and the page scrolls) on a short one.
    final dial = (height - 330).clamp(170.0, 280.0).clamp(0.0, width - 56);
    final showVoice = c.voiceAvailable || c.cuesAvailable;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      children: [
        Center(
          child: Text(tempoName(c.bpm),
              key: const Key('tempo-name'),
              style: t.textTheme.titleMedium?.copyWith(color: t.colorScheme.onSurfaceVariant)),
        ),
        const SizedBox(height: 8),
        Center(
          child: TempoDial(
            key: const Key('tempo-dial'),
            bpm: c.bpm,
            size: dial,
            onChanged: c.setBpm,
            onCenterTap: () => editTempo(context, c),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HoldRepeatButton(
                icon: Icons.remove, label: 'Slower', size: 48, onStep: () => c.nudgeBpm(-1)),
            const SizedBox(width: 20),
            OutlinedButton(
              key: const Key('tap-tempo'),
              onPressed: () => c.tapTempo(),
              child: const Text('Tap'),
            ),
            const SizedBox(width: 20),
            HoldRepeatButton(
                icon: Icons.add, label: 'Faster', size: 48, onStep: () => c.nudgeBpm(1)),
          ],
        ),
        const SizedBox(height: 18),
        _BeatIndicator(controller: c),
        const SizedBox(height: 18),
        GridView.count(
          crossAxisCount: 2,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 10,
          crossAxisSpacing: 10,
          childAspectRatio: 2.6,
          children: [
            _SettingTile(
              key: const Key('tile-meter'),
              label: 'Meter',
              value: '${c.num}/${c.den}',
              onTap: () => _openSheet(context, c, 'Time signature', (c) => _SignatureBody(controller: c)),
            ),
            _SettingTile(
              key: const Key('tile-subdivision'),
              label: 'Subdivision',
              value: c.subdiv == 1 ? 'Off' : '${c.subdiv} per beat',
              onTap: () => _openSheet(context, c, 'Subdivision', (c) => _SubdivisionBody(controller: c)),
            ),
            _SettingTile(
              key: const Key('tile-count-in'),
              label: 'Count-in',
              value: !c.countInEnabled ? 'Off' : (c.countInBars == 1 ? '1 bar' : '${c.countInBars} bars'),
              onTap: () => _openSheet(context, c, 'Count-in', (c) => _CountInBody(controller: c)),
            ),
            if (showVoice)
              _SettingTile(
                key: const Key('tile-voice'),
                label: 'Voice',
                value: _voiceSummary(c),
                onTap: () => _openSheet(context, c, 'Voice', (c) => _VoiceBody(controller: c)),
              ),
          ],
        ),
      ],
    );
  }
}

String _voiceSummary(MetronomeController c) {
  final counting = c.voiceEnabled;
  final announcing = c.cuesEnabled && c.cuesAvailable;
  if (counting && announcing) return 'Counting, sections';
  if (counting) return 'Counting';
  if (announcing) return 'Sections';
  return 'Off';
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({super.key, required this.label, required this.value, required this.onTap});
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Material(
      color: cs.surfaceContainer,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(label,
                        style: t.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                    Text(value,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.titleMedium),
                  ],
                ),
              ),
              Icon(Icons.chevron_right, color: cs.outline),
            ],
          ),
        ),
      ),
    );
  }
}

/// A bottom sheet that edits one group of settings and updates live.
Future<void> _openSheet(
  BuildContext context,
  MetronomeController controller,
  String title,
  Widget Function(MetronomeController) body,
) {
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (ctx) => ListenableBuilder(
      listenable: controller,
      builder: (ctx, _) {
        final t = Theme.of(ctx);
        return SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: t.textTheme.titleLarge),
              const SizedBox(height: 16),
              body(controller),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton(
                  key: const Key('sheet-done'),
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Done'),
                ),
              ),
            ],
          ),
        );
      },
    ),
  );
}

// ----------------------------------------------------------------- wide layout

class _WideBody extends StatelessWidget {
  const _WideBody({required this.controller, required this.twoColumns});
  final MetronomeController controller;
  final bool twoColumns;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final cards = <Widget>[
      _SignatureCard(controller: c),
      const SizedBox(height: 12),
      _SubdivisionCard(controller: c),
      const SizedBox(height: 12),
      _CountInCard(controller: c),
      if (c.voiceAvailable || c.cuesAvailable) ...[
        const SizedBox(height: 12),
        _VoiceCard(controller: c),
      ],
    ];
    final tempo = <Widget>[
      _TempoSection(controller: c),
      const SizedBox(height: 16),
      _BeatIndicator(controller: c),
    ];
    if (twoColumns) {
      return Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 1100),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 16, 24, 8),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(flex: 5, child: ListView(children: tempo)),
                const SizedBox(width: 24),
                Expanded(flex: 6, child: ListView(children: cards)),
              ],
            ),
          ),
        ),
      );
    }
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          children: [...tempo, const SizedBox(height: 16), ...cards],
        ),
      ),
    );
  }
}

class _TempoSection extends StatelessWidget {
  const _TempoSection({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final c = controller;
    return Column(
      children: [
        InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () => editTempo(context, controller),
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
    return _Card(
      title: 'Time signature',
      trailing: Text('${c.num}/${c.den}',
          key: const Key('signature-value'), style: Theme.of(context).textTheme.titleLarge),
      child: _SignatureBody(controller: c),
    );
  }
}

class _SignatureBody extends StatelessWidget {
  const _SignatureBody({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context);
    final options = groupingOptions(c.num, c.den);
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
                for (final d in allowedDenominators) ButtonSegment(value: d, label: Text('$d')),
              ],
              selected: {c.den},
              onSelectionChanged: (s) => c.setDenominator(s.first),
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
          const SizedBox(height: 6),
          Text(
            c.groups.isEmpty
                ? 'Only the first beat of the bar is accented.'
                : 'The first beat is accented most; each group start a little less.',
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
          ),
        ],
      ],
    );
  }
}

class _SubdivisionCard extends StatelessWidget {
  const _SubdivisionCard({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) =>
      _Card(title: 'Subdivision', child: _SubdivisionBody(controller: controller));
}

class _SubdivisionBody extends StatelessWidget {
  const _SubdivisionBody({required this.controller});
  final MetronomeController controller;

  static const _options = [(1, 'Off'), (2, '2'), (3, '3'), (4, '4'), (6, '6')];

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final t = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final (n, label) in _options)
              ChoiceChip(
                label: Text(label),
                selected: c.subdiv == n,
                onSelected: (_) => c.setSubdivision(n),
              ),
          ],
        ),
        const SizedBox(height: 6),
        Text('Quiet ticks between the beats: 2 = eighths, 3 = triplets, 4 = sixteenths.',
            style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
      ],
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
      child: _CountInBars(controller: c),
    );
  }
}

/// The bars choice only; the on/off switch is in the card header or the sheet body.
class _CountInBars extends StatelessWidget {
  const _CountInBars({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Wrap(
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
          onSelectionChanged: c.countInEnabled ? (s) => c.setCountInBars(s.first) : null,
        ),
      ],
    );
  }
}

class _CountInBody extends StatelessWidget {
  const _CountInBody({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SwitchListTile(
          key: const Key('count-in-switch'),
          contentPadding: EdgeInsets.zero,
          title: const Text('Count in before starting'),
          value: c.countInEnabled,
          onChanged: c.setCountInEnabled,
        ),
        const SizedBox(height: 8),
        _CountInBars(controller: c),
      ],
    );
  }
}

class _VoiceCard extends StatelessWidget {
  const _VoiceCard({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) =>
      _Card(title: 'Voice', child: _VoiceBody(controller: controller));
}

class _VoiceBody extends StatelessWidget {
  const _VoiceBody({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final active = c.voiceEnabled || (c.cuesEnabled && c.cuesAvailable);
    return Column(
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
    );
  }
}
