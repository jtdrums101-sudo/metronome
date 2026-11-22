import 'package:permission_handler/permission_handler.dart';

enum MicAccess {
  granted,

  /// The user said no this time; asking again shows the prompt again.
  denied,

  /// The user said "don't ask again": only the system settings can change it.
  blocked,
}

/// Asking for permission to use the microphone (Android asks at run time).
abstract class MicrophonePermission {
  Future<MicAccess> request();
  Future<void> openSettings();
}

class SystemMicrophonePermission implements MicrophonePermission {
  const SystemMicrophonePermission();

  @override
  Future<MicAccess> request() async {
    final s = await Permission.microphone.request();
    if (s.isGranted) return MicAccess.granted;
    if (s.isPermanentlyDenied) return MicAccess.blocked;
    return MicAccess.denied;
  }

  @override
  Future<void> openSettings() => openAppSettings();
}

class FakeMicrophonePermission implements MicrophonePermission {
  FakeMicrophonePermission([this.result = MicAccess.granted]);
  MicAccess result;
  int requests = 0;
  int settingsOpened = 0;

  @override
  Future<MicAccess> request() async {
    requests++;
    return result;
  }

  @override
  Future<void> openSettings() async => settingsOpened++;
}
