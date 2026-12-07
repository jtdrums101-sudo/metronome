import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

/// Where the user's settings (sounds, tempo, meter, voice, export choices) are kept
/// between launches, as one JSON object.
abstract class SettingsRepository {
  Future<Map<String, dynamic>> load();
  Future<void> save(Map<String, dynamic> settings);
}

class MemorySettingsRepository implements SettingsRepository {
  MemorySettingsRepository([Map<String, dynamic>? initial]) : settings = initial ?? {};
  Map<String, dynamic> settings;
  int saveCount = 0;

  @override
  Future<Map<String, dynamic>> load() async => Map.of(settings);

  @override
  Future<void> save(Map<String, dynamic> s) async {
    settings = Map.of(s);
    saveCount++;
  }
}

/// `settings.json` in the app's documents folder (next to the songs).
class FileSettingsRepository implements SettingsRepository {
  FileSettingsRepository({this.directory});
  final Directory? directory;

  Future<File> _file() async {
    final base = directory ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}metronome');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}settings.json');
  }

  @override
  Future<Map<String, dynamic>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return {};
      return jsonDecode(await file.readAsString()) as Map<String, dynamic>;
    } catch (_) {
      return {}; // damaged or unreadable: start from the defaults
    }
  }

  @override
  Future<void> save(Map<String, dynamic> s) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(s));
    await tmp.rename(file.path);
  }
}
