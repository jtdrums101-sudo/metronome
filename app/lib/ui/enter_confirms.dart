import 'package:flutter/widgets.dart';
import 'package:flutter/services.dart';

/// Makes the Enter key (also the one on the number pad) confirm a dialog, wherever the
/// keyboard focus is inside it: on the confirm button, on Cancel after tabbing around, or in
/// a text field. Escape closes the dialog as usual. Put it around the dialog, and keep one
/// control inside autofocused so the dialog holds the focus from the start.
class EnterConfirms extends StatelessWidget {
  const EnterConfirms({super.key, required this.onConfirm, required this.child});

  final VoidCallback onConfirm;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Shortcuts(
      shortcuts: const {
        SingleActivator(LogicalKeyboardKey.enter): _ConfirmIntent(),
        SingleActivator(LogicalKeyboardKey.numpadEnter): _ConfirmIntent(),
      },
      child: Actions(
        actions: {
          _ConfirmIntent: CallbackAction<_ConfirmIntent>(
            onInvoke: (_) {
              onConfirm();
              return null;
            },
          ),
        },
        child: child,
      ),
    );
  }
}

class _ConfirmIntent extends Intent {
  const _ConfirmIntent();
}
