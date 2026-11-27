import 'package:flutter/widgets.dart';

/// Closes the on-screen keyboard. Use it for `onTapOutside` and `onSubmitted` of text
/// fields: on Android a field keeps focus until told otherwise, and when a menu or sheet
/// closes the system gives focus (and the keyboard) back to it, which jumps the list to it.
void closeKeyboard([Object? _]) => FocusManager.instance.primaryFocus?.unfocus();
