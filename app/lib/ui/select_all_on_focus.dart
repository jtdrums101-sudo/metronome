import 'package:flutter/material.dart';

/// Wrap a short text field (a tempo, a bar count, a name) so that focusing it selects
/// everything in it: whatever is typed next replaces the old text, with no backspacing.
/// Works for [TextField] and [TextFormField] alike. Not for long free-text areas.
class SelectAllOnFocus extends StatefulWidget {
  const SelectAllOnFocus({super.key, required this.child});
  final Widget child;

  @override
  State<SelectAllOnFocus> createState() => _SelectAllOnFocusState();
}

class _SelectAllOnFocusState extends State<SelectAllOnFocus> {
  bool _focused = false;
  bool _pointerDown = false;

  /// True from gaining focus by a click or tap until that pointer is released: a click lands
  /// the caret when it is released, which would undo the selection.
  bool _fresh = false;

  EditableTextState? _editable() {
    EditableTextState? found;
    void visit(Element e) {
      if (found != null) return;
      if (e is StatefulElement && e.state is EditableTextState) {
        found = e.state as EditableTextState;
        return;
      }
      e.visitChildren(visit);
    }

    if (mounted) (context as Element).visitChildren(visit);
    return found;
  }

  void _selectAll() {
    // after the frame, so it comes after the click or tap has placed its caret
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final editable = _editable();
      if (editable == null || !editable.widget.focusNode.hasFocus) return;
      final c = editable.widget.controller;
      if (c.text.isEmpty) return;
      c.selection = TextSelection(baseOffset: 0, extentOffset: c.text.length);
    });
  }

  void _onFocus(bool has) {
    if (has == _focused)
      return; // the callback also fires for unrelated focus changes
    _focused = has;
    if (has) {
      _fresh = _pointerDown;
      _selectAll();
    } else {
      _fresh = false;
    }
  }

  void _onPointerUp() {
    _pointerDown = false;
    if (_fresh) {
      _fresh = false;
      _selectAll();
    }
  }

  @override
  Widget build(BuildContext context) => Listener(
    onPointerDown: (_) => _pointerDown = true,
    onPointerUp: (_) => _onPointerUp(),
    onPointerCancel: (_) => _pointerDown = false,
    child: Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: _onFocus,
      child: widget.child,
    ),
  );
}
