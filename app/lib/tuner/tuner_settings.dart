import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

import 'tunings.dart';

/// What the tuner remembers between launches.
class TunerSettings {
  const TunerSettings({this.tuningId = 'standard-e', this.referenceHz = 440});
  final String tuningId;

  /// The pitch of A4 in Hz.
  final double referenceHz;

  TunerSettings copyWith({String? tuningId, double? referenceHz}) => TunerSettings(
        tuningId: tuningId ?? this.tuningId,
        referenceHz: (referenceHz ?? this.referenceHz).clamp(minReferenceHz, maxReferenceHz),
      );

  Map<String, dynamic> toJson() => {'tuningId': tuningId, 'referenceHz': referenceHz};

  factory TunerSettings.fromJson(Map<String, dynamic> j) {
    final hz = j['referenceHz'];
    return TunerSettings(
      tuningId: tuningById(j['tuningId'] as String?).id,
      referenceHz: (hz is num ? hz.toDouble() : 440.0).clamp(minReferenceHz, maxReferenceHz),
    );
  }
}

abstract class TunerSettingsRepository {
  Future<TunerSettings> load();
  Future<void> save(TunerSettings settings);
}

class MemoryTunerSettingsRepository implements TunerSettingsRepository {
  MemoryTunerSettingsRepository([this.settings = const TunerSettings()]);
  TunerSettings settings;

  @override
  Future<TunerSettings> load() async => settings;

  @override
  Future<void> save(TunerSettings s) async => settings = s;
}

class FileTunerSettingsRepository implements TunerSettingsRepository {
  FileTunerSettingsRepository({this.directory});
  final Directory? directory;

  Future<File> _file() async {
    final base = directory ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}metronome');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}tuner.json');
  }

  @override
  Future<TunerSettings> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return const TunerSettings();
      return TunerSettings.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return const TunerSettings(); // damaged or unreadable: start from the defaults
    }
  }

  @override
  Future<void> save(TunerSettings s) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(s.toJson()));
    await tmp.rename(file.path);
  }
}
