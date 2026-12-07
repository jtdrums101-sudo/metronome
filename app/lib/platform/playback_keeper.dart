import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the app alive while the metronome plays. On Android that is a foreground
/// service (otherwise the click stops when the screen locks); elsewhere nothing is needed.
abstract class PlaybackKeeper {
  /// Call when playback starts (and again when the shown tempo changes). [label] is shown
  /// in the notification; [bpm], when given, is its title and adds tempo down / up buttons.
  Future<void> start({required String label, int? bpm});

  /// Set by the controller: receives the notification's button presses
  /// ("stop", "tempoDown", "tempoUp").
  void Function(String command)? onCommand;

  /// Call when playback stops.
  Future<void> stop();
}

class NoopPlaybackKeeper implements PlaybackKeeper {
  const NoopPlaybackKeeper();
  @override
  Future<void> start({required String label, int? bpm}) async {}
  @override
  void Function(String command)? get onCommand => null;
  @override
  set onCommand(void Function(String command)? value) {}
  @override
  Future<void> stop() async {}
}

/// Talks to PlaybackService.kt through a method channel.
class AndroidPlaybackKeeper implements PlaybackKeeper {
  AndroidPlaybackKeeper({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('metronome/playback') {
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'command') onCommand?.call(call.arguments as String);
    });
  }

  final MethodChannel _channel;

  @override
  void Function(String command)? onCommand;
  bool _askedForNotifications = false;

  @override
  Future<void> start({required String label, int? bpm}) async {
    try {
      if (!_askedForNotifications) {
        _askedForNotifications = true;
        await _channel.invokeMethod<void>('requestNotificationPermission');
      }
      await _channel.invokeMethod<void>('start', {'text': label, if (bpm != null) 'bpm': bpm});
    } on PlatformException catch (e) {
      // The metronome keeps working in the foreground even if the service cannot start.
      debugPrint('Could not start the playback service: ${e.message}');
    } on MissingPluginException {
      debugPrint('Playback service is not available on this platform');
    }
  }

  @override
  Future<void> stop() async {
    try {
      await _channel.invokeMethod<void>('stop');
    } on PlatformException catch (e) {
      debugPrint('Could not stop the playback service: ${e.message}');
    } on MissingPluginException {
      // nothing to stop
    }
  }
}
