import 'package:flutter/services.dart';

const _channel = MethodChannel('metronome/playback');

/// Keeps the screen lit (Android) while a page that listens or times something is open, so
/// the phone's screen timeout does not blank it halfway through. Does nothing elsewhere.
Future<void> keepScreenOn(bool on) async {
  try {
    await _channel.invokeMethod<void>('keepScreenOn', {'on': on});
  } catch (_) {
    // not Android (or no activity yet): nothing to do
  }
}
