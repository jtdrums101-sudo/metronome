import 'dart:convert';

import 'package:flutter/services.dart';

import '../engine/metro_engine.dart';
import '../engine/sound_library.dart';
import 'drum.dart';

/// The drum sounds from assets/drums, loaded into the engine.
class DrumKit {
  const DrumKit(this.soundIds);

  /// Engine sound id for each drum and hit strength: `[drum.index * 3 + layer]`; -1 = missing.
  final List<int> soundIds;

  bool get available => soundIds.any((id) => id >= 0);

  static const none = DrumKit([]);

  static Future<DrumKit> load(
    MetroEngine engine, {
    AssetBundle? bundle,
    String dir = 'assets/drums',
  }) async {
    final b = bundle ?? rootBundle;
    final kit = jsonDecode(await b.loadString('$dir/kit.json')) as Map<String, dynamic>;
    final ids = List<int>.filled(Drum.values.length * drumLayers, -1);
    for (final raw in (kit['drums'] as List)) {
      final m = raw as Map<String, dynamic>;
      final drum = Drum.values.where((d) => d.kitId == m['id']);
      if (drum.isEmpty) continue;
      final layers = (m['layers'] as List).cast<String>();
      for (var l = 0; l < layers.length && l < drumLayers; l++) {
        final data = await b.load('$dir/${layers[l]}');
        final wav = decodeWav(data.buffer.asUint8List(data.offsetInBytes, data.lengthInBytes));
        ids[drum.first.index * drumLayers + l] =
            engine.loadSound('Drum ${m['name']} ${l + 1}', wav.samples, wav.sampleRate);
      }
    }
    return DrumKit(ids);
  }
}
