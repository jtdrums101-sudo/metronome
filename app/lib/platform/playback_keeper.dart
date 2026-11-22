import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Keeps the app alive while the metronome plays. On Android that is a foreground
/// service (otherwise the click stops when the screen locks); elsewhere nothing is needed.
abstract class PlaybackKeeper {
  /// Call when playback starts. [label] is shown in the notification.
  Future<void> start({required String label});

  /// Call when playback stops.
  Future<void> stop();
}

class NoopPlaybackKeeper implements PlaybackKeeper {
  const NoopPlaybackKeeper();
  @override
  Future<void> start({required String label}) async {}
  @override
  Future<void> stop() async {}
}

/// Talks to PlaybackService.kt through a method channel.
class AndroidPlaybackKeeper implements PlaybackKeeper {
  AndroidPlaybackKeeper({MethodChannel? channel})
      : _channel = channel ?? const MethodChannel('metronome/playback');

  final MethodChannel _channel;
  bool _askedForNotifications = false;

  @override
  Future<void> start({required String label}) async {
    try {
      if (!_askedForNotifications) {
        _askedForNotifications = true;
        await _channel.invokeMethod<void>('requestNotificationPermission');
      }
      await _channel.invokeMethod<void>('start', {'text': label});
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
