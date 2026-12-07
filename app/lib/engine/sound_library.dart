import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/services.dart';

import 'metro_engine.dart';
import 'models.dart';

/// One selectable sound in the library.
class SoundEntry {
  const SoundEntry({
    required this.slug,
    required this.name,
    required this.category,
    required this.engineId,
  });

  final String slug;
  final String name;
  final String category;

  /// Id to use in [RoleSettings.soundId].
  final int engineId;
}

/// The recorded sounds shipped in assets/sounds, loaded into the engine.
class SoundLibrary {
  const SoundLibrary(this.entries);

  /// Fallback that exposes whatever the engine already has (placeholders).
  factory SoundLibrary.fromEngine(MetroEngine engine) => SoundLibrary([
        for (var i = 0; i < engine.soundNames.length; i++)
          SoundEntry(
            slug: engine.soundNames[i],
            name: engine.soundNames[i],
            category: 'Built-in',
            engineId: i,
          ),
      ]);

  final List<SoundEntry> entries;

  SoundEntry? bySlug(String slug) {
    for (final e in entries) {
      if (e.slug == slug) return e;
    }
    return null;
  }

  SoundEntry? byEngineId(int id) {
    for (final e in entries) {
      if (e.engineId == id) return e;
    }
    return null;
  }

  /// Reads assets/sounds/library.json and loads every sound into [engine].
  static Future<SoundLibrary> load(
    MetroEngine engine, {
    AssetBundle? bundle,
    String dir = 'assets/sounds',
  }) async {
    final b = bundle ?? rootBundle;
    final manifest = jsonDecode(await b.loadString('$dir/library.json')) as List;
    final entries = <SoundEntry>[];
    for (final raw in manifest) {
      final m = raw as Map<String, dynamic>;
      final data = await b.load('$dir/${m['file']}');
      final wav = decodeWav(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      final id = engine.loadSound(m['name'] as String, wav.samples, wav.sampleRate);
      entries.add(SoundEntry(
        slug: m['id'] as String,
        name: m['name'] as String,
        category: m['category'] as String,
        engineId: id,
      ));
    }
    if (entries.isEmpty) throw const FormatException('Sound library is empty');
    return SoundLibrary(entries);
  }
}

/// Starting sounds: warm claves (the beat four semitones below the accent), and a
/// cowbell count-in. Falls back to the first sound if a slug is missing.
Map<SoundRole, RoleSettings> defaultRolesFor(SoundLibrary lib) {
  int id(String slug) => (lib.bySlug(slug) ?? lib.entries.first).engineId;
  return {
    SoundRole.accent:
        RoleSettings(soundId: id('claves-warm'), semitones: 0, gain: 1.0),
    SoundRole.beat:
        RoleSettings(soundId: id('claves-warm'), semitones: -4, gain: 0.9),
    SoundRole.sub:
        RoleSettings(soundId: id('woodblock-light'), semitones: -2, gain: 0.55),
    SoundRole.countInAccent:
        RoleSettings(soundId: id('cowbell-open'), gain: 0.9),
    SoundRole.countInBeat:
        RoleSettings(soundId: id('cowbell-muted'), gain: 0.9),
  };
}

/// Minimal WAV reader: 16-bit PCM, any channel count (mixed down to mono).
({Float32List samples, int sampleRate}) decodeWav(Uint8List bytes) {
  final bd = ByteData.sublistView(bytes);
  String tag(int o) => String.fromCharCodes(bytes.sublist(o, o + 4));
  if (bytes.length < 12 || tag(0) != 'RIFF' || tag(8) != 'WAVE') {
    throw const FormatException('Not a WAV file');
  }
  int? rate, channels, bits, format;
  int dataStart = -1, dataLen = 0;
  var pos = 12;
  while (pos + 8 <= bytes.length) {
    final id = tag(pos);
    final size = bd.getUint32(pos + 4, Endian.little);
    final body = pos + 8;
    if (id == 'fmt ') {
      format = bd.getUint16(body, Endian.little);
      channels = bd.getUint16(body + 2, Endian.little);
      rate = bd.getUint32(body + 4, Endian.little);
      bits = bd.getUint16(body + 14, Endian.little);
    } else if (id == 'data') {
      dataStart = body;
      dataLen = size.clamp(0, bytes.length - body);
    }
    pos = body + size + (size & 1);
  }
  if (format != 1 || bits != 16 || channels == null || rate == null || dataStart < 0) {
    throw const FormatException('Only 16-bit PCM WAV is supported');
  }
  final frames = dataLen ~/ (2 * channels);
  final out = Float32List(frames);
  for (var i = 0; i < frames; i++) {
    var acc = 0;
    for (var c = 0; c < channels; c++) {
      acc += bd.getInt16(dataStart + (i * channels + c) * 2, Endian.little);
    }
    out[i] = acc / channels / 32768.0;
  }
  return (samples: out, sampleRate: rate);
}

/// The spoken count words ("one".."sixteen") shipped in assets/voice.
class VoiceLibrary {
  const VoiceLibrary(this.wordSoundIds);

  /// Engine sound id per beat number: index 0 is the word for beat 1.
  final List<int> wordSoundIds;

  bool get available => wordSoundIds.isNotEmpty;

  static Future<VoiceLibrary> load(
    MetroEngine engine, {
    AssetBundle? bundle,
    String dir = 'assets/voice',
  }) async {
    final b = bundle ?? rootBundle;
    final manifest = (jsonDecode(await b.loadString('$dir/library.json')) as List)
        .cast<Map<String, dynamic>>()
      ..sort((a, c) => (a['n'] as int).compareTo(c['n'] as int));
    final ids = <int>[];
    for (final m in manifest) {
      final data = await b.load('$dir/${m['file']}');
      final wav = decodeWav(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      final id = engine.loadSound('Voice ${m['word']}', wav.samples, wav.sampleRate);
      engine.setSoundAnchor(id, (m['anchorMs'] as num).toDouble());
      ids.add(id);
    }
    return VoiceLibrary(ids);
  }
}

/// The spoken section names (intro, verse, chorus, ...) shipped in assets/cues.
class CueLibrary {
  const CueLibrary(this.wordSoundIds);

  /// Engine sound id per [CueWord] in enum order (-1 = missing).
  final List<int> wordSoundIds;

  bool get available => wordSoundIds.any((id) => id >= 0);

  static Future<CueLibrary> load(
    MetroEngine engine, {
    AssetBundle? bundle,
    String dir = 'assets/cues',
  }) async {
    final b = bundle ?? rootBundle;
    final manifest = (jsonDecode(await b.loadString('$dir/library.json')) as List)
        .cast<Map<String, dynamic>>();
    final ids = List<int>.filled(CueWord.values.length, -1);
    for (final m in manifest) {
      final cue = CueWord.fromKey(m['key'] as String?);
      if (cue == null) continue;
      final data = await b.load('$dir/${m['file']}');
      final wav = decodeWav(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
      ids[cue.index] = engine.loadSound('Voice ${m['label']}', wav.samples, wav.sampleRate);
    }
    return CueLibrary(ids);
  }
}
