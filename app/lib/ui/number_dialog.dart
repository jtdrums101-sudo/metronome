import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import 'enter_confirms.dart';
import 'select_all_on_focus.dart';

/// Asks for a whole number between [min] and [max]; returns null if cancelled.
Future<int?> showNumberDialog(
  BuildContext context, {
  required String title,
  required int initial,
  required int min,
  required int max,
  String? suffix,
}) {
  final text = TextEditingController(text: '$initial');
  return showDialog<int>(
    context: context,
    builder: (ctx) => EnterConfirms(
      onConfirm: () => Navigator.pop(ctx, int.tryParse(text.text)?.clamp(min, max)),
      child: AlertDialog(
      title: Text(title),
      content: SelectAllOnFocus(child: TextField(
        controller: text,
        autofocus: true,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: InputDecoration(suffixText: suffix, helperText: '$min – $max'),
        onSubmitted: (v) => Navigator.pop(ctx, int.tryParse(v)?.clamp(min, max)),
      )),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
        FilledButton(
          onPressed: () => Navigator.pop(ctx, int.tryParse(text.text)?.clamp(min, max)),
          child: const Text('Set'),
        ),
      ],
    ),
    ),
  );
}
