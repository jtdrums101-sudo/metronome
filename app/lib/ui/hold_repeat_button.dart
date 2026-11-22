import 'dart:async';

import 'package:flutter/material.dart';

/// Round icon button that steps once on press and keeps stepping while held.
class HoldRepeatButton extends StatefulWidget {
  const HoldRepeatButton({
    super.key,
    required this.icon,
    required this.label,
    required this.onStep,
    this.size = 52,
  });

  final IconData icon;
  final String label;
  final VoidCallback onStep;
  final double size;

  @override
  State<HoldRepeatButton> createState() => _HoldRepeatButtonState();
}

class _HoldRepeatButtonState extends State<HoldRepeatButton> {
  Timer? _delay;
  Timer? _repeat;

  void _down() {
    widget.onStep();
    _delay = Timer(const Duration(milliseconds: 400), () {
      _repeat = Timer.periodic(
          const Duration(milliseconds: 70), (_) => widget.onStep());
    });
  }

  void _up() {
    _delay?.cancel();
    _repeat?.cancel();
    _delay = _repeat = null;
  }

  @override
  void dispose() {
    _up();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: widget.label,
      onTap: widget.onStep,
      child: Tooltip(
        message: widget.label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTapDown: (_) => _down(),
          onTapUp: (_) => _up(),
          onTapCancel: _up,
          child: Container(
            width: widget.size,
            height: widget.size,
            decoration: BoxDecoration(
              color: cs.secondaryContainer,
              shape: BoxShape.circle,
            ),
            child: Icon(widget.icon,
                size: widget.size < 48 ? 20 : 24, color: cs.onSecondaryContainer),
          ),
        ),
      ),
    );
  }
}
