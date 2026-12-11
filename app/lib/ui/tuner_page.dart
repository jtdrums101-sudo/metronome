import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';
import '../tuner/tuner_controller.dart';
import '../tuner/tunings.dart';
import 'breakpoints.dart';
import 'hold_repeat_button.dart';
import 'settings_sheet.dart';

/// The guitar tuner. It listens only while this tab is open and the app is in front.
class TunerPage extends StatefulWidget {
  const TunerPage({super.key, required this.controller, required this.active});
  final TunerController controller;

  /// True while the Tuner tab is the one showing.
  final bool active;

  @override
  State<TunerPage> createState() => _TunerPageState();
}

class _TunerPageState extends State<TunerPage> with WidgetsBindingObserver {
  TunerController get c => widget.controller;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (widget.active) c.start();
  }

  @override
  void didUpdateWidget(TunerPage old) {
    super.didUpdateWidget(old);
    if (widget.active && !old.active) c.start();
    if (!widget.active && old.active) c.stop();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      if (widget.active) c.start();
    } else if (state == AppLifecycleState.paused || state == AppLifecycleState.inactive) {
      c.stop(); // the microphone is only on while the tuner is in front
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    c.stop();
    super.dispose();
  }

  Color _stateColor(BuildContext context) {
    final cents = c.cents;
    if (cents == null) return Theme.of(context).colorScheme.onSurfaceVariant;
    final a = cents.abs();
    final base = a <= TunerController.inTuneCents
        ? Palette.teal
        : (a <= 5 ? Palette.sand : Palette.redTint);
    // a held reading (the string has faded) is dimmed: it is not live any more
    return c.held ? base.withValues(alpha: 0.5) : base;
  }

  Future<void> _pickTuning() async {
    final picked = await showModalBottomSheet<Tuning>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      constraints: const BoxConstraints(maxWidth: 560),
      builder: (ctx) {
        final t = Theme.of(ctx);
        final groups = <String>[];
        for (final tn in tunings) {
          if (!groups.contains(tn.group)) groups.add(tn.group);
        }
        return ListView(
          padding: EdgeInsets.only(bottom: 16 + sheetBottomInset(ctx)),
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text('Tuning', style: t.textTheme.titleLarge),
            ),
            for (final g in groups) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 2),
                child: Text(g,
                    style: t.textTheme.labelLarge?.copyWith(color: t.colorScheme.onSurfaceVariant)),
              ),
              for (final tn in tunings.where((x) => x.group == g))
                ListTile(
                  key: Key('tuning-${tn.id}'),
                  title: Text(tn.name),
                  subtitle: Text(tn.summary),
                  selected: tn.id == c.tuning.id,
                  selectedColor: Palette.redTint,
                  trailing: tn.id == c.tuning.id ? const Icon(Icons.check) : null,
                  onTap: () => Navigator.pop(ctx, tn),
                ),
            ],
          ],
        );
      },
    );
    if (picked != null) c.setTuning(picked);
  }

  void _pickReference() {
    showSettingsSheet(
      context,
      title: 'Reference pitch',
      listenable: c,
      body: (ctx) {
        final t = Theme.of(ctx);
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('The pitch of the A above middle C. Almost everything is tuned to 440 Hz.',
                style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant)),
            const SizedBox(height: 16),
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                HoldRepeatButton(
                    icon: Icons.remove,
                    label: 'Lower reference pitch',
                    size: 48,
                    onStep: () => c.setReferenceHz(c.referenceHz - 0.5)),
                SizedBox(
                  width: 150,
                  child: Text('A4 = ${c.referenceHz.toStringAsFixed(1)} Hz',
                      key: const Key('reference-value'),
                      textAlign: TextAlign.center,
                      style: t.textTheme.titleLarge),
                ),
                HoldRepeatButton(
                    icon: Icons.add,
                    label: 'Raise reference pitch',
                    size: 48,
                    onStep: () => c.setReferenceHz(c.referenceHz + 0.5)),
              ],
            ),
            const SizedBox(height: 8),
            Center(
              child: TextButton(
                key: const Key('reference-reset'),
                onPressed: c.referenceHz == 440 ? null : () => c.setReferenceHz(440),
                child: const Text('Back to 440 Hz'),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    return ListenableBuilder(
      listenable: c,
      builder: (context, _) => centeredColumn(
        560,
        const EdgeInsets.fromLTRB(16, 16, 16, 24),
        (padding) => ListView(
          padding: padding,
          children: [
            Row(
              children: [
                Expanded(child: Text('Tuner', style: t.textTheme.headlineMedium)),
                ActionChip(
                  key: const Key('reference-chip'),
                  avatar: const Icon(Icons.tune, size: 18),
                  label: Text('A = ${c.referenceHz.toStringAsFixed(c.referenceHz % 1 == 0 ? 0 : 1)} Hz'),
                  onPressed: _pickReference,
                ),
              ],
            ),
            const SizedBox(height: 12),
            _TuningCard(controller: c, onTap: _pickTuning),
            const SizedBox(height: 12),
            if (c.status == TunerStatus.denied ||
                c.status == TunerStatus.blocked ||
                c.status == TunerStatus.noInput)
              _AccessCard(controller: c)
            else ...[
              _Readout(controller: c, color: _stateColor(context)),
              const SizedBox(height: 4),
              _Gauge(controller: c, color: _stateColor(context)),
              const SizedBox(height: 4),
              _Advice(controller: c, color: _stateColor(context)),
              const SizedBox(height: 18),
              _StringRow(controller: c),
              const SizedBox(height: 20),
              _LevelBar(controller: c),
            ],
          ],
        ),
      ),
    );
  }
}

class _TuningCard extends StatelessWidget {
  const _TuningCard({required this.controller, required this.onTap});
  final TunerController controller;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final tn = controller.tuning;
    return Card(
      child: InkWell(
        key: const Key('tuning-card'),
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 12, 12),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text('Tuning', style: t.textTheme.labelMedium?.copyWith(color: cs.onSurfaceVariant)),
                    Text(tn.name,
                        key: const Key('tuning-name'),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: t.textTheme.titleMedium),
                    Text(tn.summary,
                        key: const Key('tuning-notes'),
                        style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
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

/// The note being tuned, large, with what is heard and what it should be.
class _Readout extends StatelessWidget {
  const _Readout({required this.controller, required this.color});
  final TunerController controller;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final c = controller;
    final target = c.targetString;
    final listening = c.status == TunerStatus.listening;
    final note = target == null ? '–' : noteName(c.tuning.notes[target]);
    final heard = c.frequency;
    String line1;
    String line2;
    if (c.status == TunerStatus.asking) {
      line1 = 'Waiting for the microphone…';
      line2 = '';
    } else if (!listening) {
      line1 = 'Not listening';
      line2 = '';
    } else if (heard == null) {
      line1 = c.lockedString != null ? 'Play the ${noteName(c.tuning.notes[c.lockedString!])} string' : 'Play a string';
      line2 = target != null ? '' : 'The nearest string is picked automatically';
    } else {
      line1 = '${heard.toStringAsFixed(1)} Hz';
      line2 = 'target ${c.targetFrequency(target!).toStringAsFixed(1)} Hz';
    }
    return Semantics(
      liveRegion: true,
      label: target == null ? line1 : '$note, ${c.cents?.toStringAsFixed(1) ?? ''} cents',
      child: Column(
        children: [
          Text(note,
              key: const Key('tuner-note'),
              style: t.textTheme.displayLarge?.copyWith(
                  fontSize: 92, fontWeight: FontWeight.w500, height: 1.0, color: color)),
          const SizedBox(height: 6),
          Text(line1,
              key: const Key('tuner-hz'),
              style: t.textTheme.titleMedium?.copyWith(color: cs.onSurface)),
          SizedBox(
            height: 20,
            child: Text(line2,
                key: const Key('tuner-target'),
                style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
          ),
        ],
      ),
    );
  }
}

/// A horizontal gauge: -50..+50 cents, zooming to -10..+10 close to the note.
class _Gauge extends StatelessWidget {
  const _Gauge({required this.controller, required this.color});
  final TunerController controller;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final range = c.fineMode ? 10.0 : 50.0;
    final cents = c.cents;
    return Semantics(
      slider: true,
      label: 'Tuning gauge',
      value: cents == null ? 'no note' : '${cents.toStringAsFixed(1)} cents',
      child: SizedBox(
        height: 96,
        child: TweenAnimationBuilder<double>(
          tween: Tween(end: cents == null ? 0 : cents.clamp(-range, range)),
          duration: const Duration(milliseconds: 220),
          curve: Curves.easeOutCubic,
          builder: (context, pos, _) => TweenAnimationBuilder<double>(
            tween: Tween(end: range),
            duration: const Duration(milliseconds: 180),
            builder: (context, shownRange, _) => CustomPaint(
              key: const Key('tuner-gauge'),
              size: const Size(double.infinity, 96),
              painter: _GaugePainter(
                position: pos,
                range: shownRange,
                active: cents != null,
                color: color,
                scheme: Theme.of(context).colorScheme,
                fine: c.fineMode,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  _GaugePainter({
    required this.position,
    required this.range,
    required this.active,
    required this.color,
    required this.scheme,
    required this.fine,
  });
  final double position;
  final double range;
  final bool active;
  final Color color;
  final ColorScheme scheme;
  final bool fine;

  @override
  void paint(Canvas canvas, Size size) {
    const pad = 14.0;
    final w = size.width - 2 * pad;
    double x(double cents) => pad + (cents + range) / (2 * range) * w;
    final mid = size.height * 0.58;

    // the in-tune zone: within one cent of the note
    final zone = Rect.fromLTRB(x(-TunerController.inTuneCents), mid - 30, x(TunerController.inTuneCents), mid + 30);
    canvas.drawRRect(RRect.fromRectAndRadius(zone, const Radius.circular(3)),
        Paint()..color = Palette.teal.withValues(alpha: 0.28));

    // the scale
    final step = fine ? 2.0 : 10.0;
    final tick = Paint()..strokeCap = StrokeCap.round;
    final count = (range / step).floor();
    for (var i = -count; i <= count; i++) {
      final cents = i * step;
      final major = cents == 0 || (fine ? cents % 10 == 0 : cents % 50 == 0);
      tick
        ..color = major ? scheme.outline : Color.lerp(scheme.outlineVariant, scheme.outline, 0.55)!
        ..strokeWidth = major ? 2.2 : 1.6;
      canvas.drawLine(Offset(x(cents), mid - (major ? 22 : 14)), Offset(x(cents), mid + (major ? 22 : 14)), tick);
    }
    // labels at the ends and in the middle
    void label(String text, double cents) {
      final tp = TextPainter(
        text: TextSpan(text: text, style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant)),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, Offset(x(cents) - tp.width / 2, mid + 30));
    }

    final r = range.round();
    label('−$r', -range);
    label('0', 0);
    label('+$r', range);

    // flat / sharp hints at the ends
    final hint = TextPainter(
      text: TextSpan(text: '♭', style: TextStyle(fontSize: 20, color: scheme.onSurfaceVariant)),
      textDirection: TextDirection.ltr,
    )..layout();
    hint.paint(canvas, Offset(pad - 2, -4));
    final sharp = TextPainter(
      text: TextSpan(text: '♯', style: TextStyle(fontSize: 20, color: scheme.onSurfaceVariant)),
      textDirection: TextDirection.ltr,
    )..layout();
    sharp.paint(canvas, Offset(size.width - pad - sharp.width + 2, -4));

    // the needle
    if (active) {
      final nx = x(position);
      canvas.drawLine(Offset(nx, mid - 36), Offset(nx, mid + 26),
          Paint()..color = color..strokeWidth = 5..strokeCap = StrokeCap.round);
      canvas.drawCircle(Offset(nx, mid - 38), 7, Paint()..color = color);
    } else {
      canvas.drawCircle(Offset(x(0), mid), 4, Paint()..color = scheme.outline);
    }
  }

  @override
  bool shouldRepaint(_GaugePainter o) =>
      o.position != position || o.range != range || o.active != active || o.color != color || o.fine != fine;
}

/// The number, and what to do about it.
class _Advice extends StatelessWidget {
  const _Advice({required this.controller, required this.color});
  final TunerController controller;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cents = controller.cents;
    String main;
    String hint;
    if (cents == null) {
      main = '— ¢';
      hint = '';
    } else {
      // whole cents: the decimals flicker on every reading and mean nothing to the ear
      final whole = cents.round();
      final sign = whole > 0 ? '+' : (whole < 0 ? '−' : '');
      main = '$sign${whole.abs()} ¢';
      if (controller.held) {
        hint = 'Held: pluck again';
      } else if (controller.inTune) {
        hint = 'In tune';
      } else if (cents < 0) {
        hint = 'Too low: tighten the string';
      } else {
        hint = 'Too high: loosen the string';
      }
    }
    return Column(
      children: [
        Text(main,
            key: const Key('tuner-cents'),
            style: t.textTheme.headlineLarge?.copyWith(color: color, fontWeight: FontWeight.w500)),
        SizedBox(
          height: 24,
          child: Text(hint,
              key: const Key('tuner-hint'),
              style: t.textTheme.titleSmall?.copyWith(color: color)),
        ),
      ],
    );
  }
}

class _StringRow extends StatelessWidget {
  const _StringRow({required this.controller});
  final TunerController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final c = controller;
    final tn = c.tuning;
    return Column(
      children: [
        // one row, however many strings: the buttons shrink to fit
        LayoutBuilder(builder: (context, box) {
          const gap = 6.0;
          final w = math.min(62.0, (box.maxWidth - gap * (tn.stringCount - 1)) / tn.stringCount);
          return Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              for (var i = 0; i < tn.stringCount; i++) ...[
                if (i > 0) const SizedBox(width: gap),
                _StringChip(
                  key: Key('string-$i'),
                  width: w,
                  note: noteName(tn.notes[i]),
                  number: tn.stringCount - i,
                  selected: c.targetString == i,
                  locked: c.lockedString == i,
                  onTap: () => c.lockString(c.lockedString == i ? null : i),
                ),
              ],
            ],
          );
        }),
        const SizedBox(height: 8),
        Text(
          c.lockedString == null
              ? 'Auto: the nearest string is picked. Tap one to lock it.'
              : 'Locked to this string. Tap it again for auto.',
          key: const Key('string-help'),
          textAlign: TextAlign.center,
          style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
        ),
      ],
    );
  }
}

class _StringChip extends StatelessWidget {
  const _StringChip({
    super.key,
    required this.width,
    required this.note,
    required this.number,
    required this.selected,
    required this.locked,
    required this.onTap,
  });
  final double width;
  final String note;
  final int number;
  final bool selected;
  final bool locked;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Semantics(
      button: true,
      selected: selected,
      label: 'String $number, $note${locked ? ', locked' : ''}',
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        color: selected ? Palette.redContainer : cs.surfaceContainer,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(
              color: locked ? Palette.redTint : (selected ? cs.primary : cs.outlineVariant),
              width: locked ? 2 : 1),
        ),
        child: InkWell(
          customBorder: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
          onTap: onTap,
          child: SizedBox(
            width: width,
            height: 58,
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Text(note,
                    style: t.textTheme.titleMedium?.copyWith(
                        color: selected ? Palette.onRedContainer : cs.onSurface)),
                Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (locked) Icon(Icons.lock, size: 11, color: Palette.redTint),
                    Text('$number',
                        style: t.textTheme.labelSmall?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _LevelBar extends StatelessWidget {
  const _LevelBar({required this.controller});
  final TunerController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    // the ear hears level roughly like this: loud sounds fill the bar, quiet ones show
    final v = math.sqrt(controller.level.clamp(0.0, 1.0)).clamp(0.0, 1.0);
    return Row(
      children: [
        Icon(Icons.mic, size: 18, color: cs.onSurfaceVariant),
        const SizedBox(width: 8),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              key: const Key('tuner-level'),
              value: v,
              minHeight: 6,
              backgroundColor: cs.surfaceContainerHighest,
              color: v > 0.85 ? Palette.sand : cs.primary,
            ),
          ),
        ),
      ],
    );
  }
}

/// Shown when the microphone is refused or missing.
class _AccessCard extends StatelessWidget {
  const _AccessCard({required this.controller});
  final TunerController controller;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final c = controller;
    final String message;
    final String button;
    final VoidCallback action;
    switch (c.status) {
      case TunerStatus.blocked:
        message = 'Microphone access is turned off for this app. Turn it on in the system settings to use the tuner.';
        button = 'Open settings';
        action = c.openSystemSettings;
      case TunerStatus.noInput:
        message = 'No microphone or audio input could be opened. Check that nothing else is using it.';
        button = 'Try again';
        action = c.start;
      default:
        message = 'The tuner listens to your guitar through the microphone, or through an audio interface you plug in. Nothing is recorded.';
        button = 'Allow microphone';
        action = c.start;
    }
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          children: [
            Icon(Icons.mic_off, size: 44, color: cs.outline),
            const SizedBox(height: 12),
            Text(message, key: const Key('access-message'), textAlign: TextAlign.center, style: t.textTheme.bodyMedium),
            const SizedBox(height: 16),
            FilledButton(key: const Key('access-button'), onPressed: action, child: Text(button)),
          ],
        ),
      ),
    );
  }
}
