import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../state/meter.dart';
import '../state/metronome_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import 'hold_repeat_button.dart';
import 'meter_picker.dart';
import 'settings_sheet.dart';
import 'voice_settings.dart';
import 'tempo_dial.dart';

Future<void> editTempo(
  BuildContext context,
  MetronomeController controller,
) async {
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
        decoration: const InputDecoration(
          suffixText: 'BPM',
          helperText: '$minBpm – $maxBpm',
        ),
        onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, int.tryParse(text.text)),
          child: const Text('Set'),
        ),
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
        return LayoutBuilder(
          builder: (context, box) {
            final phone = box.maxWidth < phoneBreakpoint;
            return Scaffold(
              backgroundColor: Colors.transparent,
              body: phone
                  ? _PhoneBody(controller: c, height: box.maxHeight)
                  : _WideBody(
                      controller: c,
                      twoColumns: box.maxWidth >= twoColumnBreakpoint,
                    ),
              // on a phone, Start / Stop is the button in the middle of the knob
              bottomNavigationBar: phone
                  ? null
                  : _StartBar(controller: c, wide: true),
            );
          },
        );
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
                style: FilledButton.styleFrom(
                  minimumSize: const Size.fromHeight(54),
                ),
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
    final dial = (height - 400).clamp(170.0, 280.0).clamp(0.0, width - 56);
    final showVoice = c.voiceAvailable || c.cuesAvailable;
    return ListView(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
      children: [
        // The tempo sits above the knob, where a turning finger cannot cover it.
        Center(
          child: InkWell(
            key: const Key('dial-bpm'),
            borderRadius: BorderRadius.circular(12),
            onTap: () => editTempo(context, c),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 2),
              child: Semantics(
                label: 'Tempo ${c.bpm} BPM. Tap to type a tempo',
                excludeSemantics: true,
                child: Text(
                  '${c.bpm}',
                  softWrap: false,
                  style: t.textTheme.displayLarge?.copyWith(
                    fontSize: 72,
                    fontWeight: FontWeight.w500,
                    height: 1.05,
                  ),
                ),
              ),
            ),
          ),
        ),
        Center(
          child: Text(
            '${tempoName(c.bpm)} · BPM',
            key: const Key('tempo-name'),
            style: t.textTheme.titleSmall?.copyWith(
              color: t.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 12),
        _BeatIndicator(controller: c),
        const SizedBox(height: 14),
        Center(
          child: TempoDial(
            key: const Key('tempo-dial'),
            bpm: c.bpm,
            size: dial,
            onChanged: c.setBpm,
            onCenterTap: c.togglePlay,
            center: Semantics(
              button: true,
              label: c.playing ? 'Stop' : 'Start',
              excludeSemantics: true,
              onTap: c.togglePlay,
              child: Container(
                key: const Key('play-button'),
                width: dial * 0.44,
                height: dial * 0.44,
                decoration: const BoxDecoration(
                  shape: BoxShape.circle,
                  color: Palette.red,
                ),
                child: Icon(
                  c.playing ? Icons.stop : Icons.play_arrow,
                  size: dial * 0.22,
                  color: Palette.onRed,
                ),
              ),
            ),
          ),
        ),
        const SizedBox(height: 4),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            HoldRepeatButton(
              icon: Icons.remove,
              label: 'Slower',
              size: 48,
              onStep: () => c.nudgeBpm(-1),
            ),
            const SizedBox(width: 20),
            OutlinedButton(
              key: const Key('tap-tempo'),
              onPressed: () => c.tapTempo(),
              child: const Text('Tap'),
            ),
            const SizedBox(width: 20),
            HoldRepeatButton(
              icon: Icons.add,
              label: 'Faster',
              size: 48,
              onStep: () => c.nudgeBpm(1),
            ),
          ],
        ),
        const SizedBox(height: 18),
        GridView(
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
            crossAxisCount: 2,
            mainAxisSpacing: 10,
            crossAxisSpacing: 10,
            // grows with the system text size, so large fonts are never cut off
            mainAxisExtent:
                62 * MediaQuery.textScalerOf(context).scale(1).clamp(1.0, 2.0),
          ),
          children: [
            _SettingTile(
              key: const Key('tile-meter'),
              label: 'Meter',
              value: '${c.num}/${c.den}',
              onTap: () => _openSheet(
                context,
                c,
                'Time signature',
                (c) => _SignatureBody(controller: c),
              ),
            ),
            _SettingTile(
              key: const Key('tile-subdivision'),
              label: 'Subdivision',
              value: c.subdiv == 1 ? 'Off' : '${c.subdiv} per beat',
              onTap: () => _openSheet(
                context,
                c,
                'Subdivision',
                (c) => _SubdivisionBody(controller: c),
              ),
            ),
            _SettingTile(
              key: const Key('tile-count-in'),
              label: 'Count-in',
              value: !c.countInEnabled
                  ? 'Off'
                  : (c.countInBars == 1 ? '1 bar' : '${c.countInBars} bars'),
              onTap: () => _openSheet(
                context,
                c,
                'Count-in',
                (c) => _CountInBody(controller: c),
              ),
            ),
            if (showVoice)
              _SettingTile(
                key: const Key('tile-voice'),
                label: 'Voice',
                value: voiceSummary(c),
                onTap: () => _openSheet(
                  context,
                  c,
                  'Voice',
                  (c) => VoiceSettings(controller: c),
                ),
              ),
          ],
        ),
      ],
    );
  }
}

class _SettingTile extends StatelessWidget {
  const _SettingTile({
    super.key,
    required this.label,
    required this.value,
    required this.onTap,
  });
  final String label;
  final String value;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Material(
      color: cs.surfaceContainer.withValues(alpha: 0.9),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: cs.outlineVariant),
      ),
      child: InkWell(
        customBorder: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
        ),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          child: Row(
            children: [
              Expanded(
                // shrinks a little rather than overflowing on a small screen at a huge text size
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: t.textTheme.labelMedium?.copyWith(
                          color: cs.onSurfaceVariant,
                        ),
                      ),
                      Text(value, maxLines: 1, style: t.textTheme.titleMedium),
                    ],
                  ),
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
) => showSettingsSheet(
  context,
  title: title,
  listenable: controller,
  body: (_) => body(controller),
);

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
    return centeredColumn(
      560,
      const EdgeInsets.fromLTRB(16, 16, 16, 8),
      (padding) => ListView(
        padding: padding,
        children: [...tempo, const SizedBox(height: 16), ...cards],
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
                Text(
                  '${c.bpm}',
                  key: const Key('bpm-value'),
                  style: t.textTheme.displayLarge?.copyWith(
                    fontSize: 96,
                    fontWeight: FontWeight.w300,
                    height: 1.05,
                  ),
                ),
                Text(
                  'BPM · ${tempoName(c.bpm)}',
                  style: t.textTheme.titleMedium?.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            HoldRepeatButton(
              icon: Icons.remove,
              label: 'Slower',
              onStep: () => c.nudgeBpm(-1),
            ),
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
              icon: Icons.add,
              label: 'Faster',
              onStep: () => c.nudgeBpm(1),
            ),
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
                border: i == 0
                    ? Border.all(color: cs.outline, width: 1.5)
                    : null,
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
            Row(
              children: [
                Expanded(child: Text(title, style: t.textTheme.titleMedium)),
                ?trailing,
              ],
            ),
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
      trailing: Text(
        '${c.num}/${c.den}',
        key: const Key('signature-value'),
        style: Theme.of(context).textTheme.titleLarge,
      ),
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
    return MeterPicker(
      num: c.num,
      den: c.den,
      groups: c.groups,
      onSignature: c.setSignature,
      onGroups: c.setGroups,
    );
  }
}

class _SubdivisionCard extends StatelessWidget {
  const _SubdivisionCard({required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) => _Card(
    title: 'Subdivision',
    child: _SubdivisionBody(controller: controller),
  );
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
        Text(
          'Quiet ticks between the beats: 2 = eighths, 3 = triplets, 4 = sixteenths.',
          style: t.textTheme.bodySmall?.copyWith(
            color: t.colorScheme.onSurfaceVariant,
          ),
        ),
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
          onSelectionChanged: c.countInEnabled
              ? (s) => c.setCountInBars(s.first)
              : null,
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
  Widget build(BuildContext context) => _Card(
    title: 'Voice',
    child: VoiceSettings(controller: controller),
  );
}
