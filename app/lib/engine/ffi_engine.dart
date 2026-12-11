import 'dart:ffi';
import 'dart:io';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../drums/drum.dart';
import 'metro_engine.dart';
import 'models.dart';

// Layouts must match core/include/metronome.h (dart:ffi applies the same ABI
// padding rules as the C compiler).
final class _NSection extends Struct {
  @Int32()
  external int bars;
  @Double()
  external double bpmStart;
  @Double()
  external double bpmEnd;
  @Int32()
  external int num;
  @Int32()
  external int den;
  @Int32()
  external int subdiv;
  @Int32()
  external int countInBars;
  @Int32()
  external int groupCount;
  @Array(8)
  external Array<Int32> groups;
  @Int32()
  external int cue;
}

final class _NPosition extends Struct {
  @Int32()
  external int section;
  @Int32()
  external int bar;
  @Int32()
  external int beat;
  @Int32()
  external int countIn;
  @Int32()
  external int finished;
  @Double()
  external double bpm;
}

const _maxGroups = 8;

/// Opens the native core (also used by the tuner).
DynamicLibrary openCoreLibrary(String? explicit) {
  final path = explicit ?? Platform.environment['METRO_CORE_LIB'];
  if (path != null && path.isNotEmpty) return DynamicLibrary.open(path);
  if (Platform.isAndroid) return DynamicLibrary.open('libmetronome_core.so');
  if (Platform.isWindows) return DynamicLibrary.open('metronome_core.dll');
  if (Platform.isMacOS) return DynamicLibrary.open('libmetronome_core.dylib');
  return DynamicLibrary.open('libmetronome_core.so');
}

/// Real engine: calls the C++ core through dart:ffi.
class FfiEngine implements MetroEngine {
  FfiEngine({
    this.sampleRate = 48000,
    bool openAudio = true,
    String? libraryPath,
  }) : _lib = openCoreLibrary(libraryPath) {
    _engine = _create(sampleRate);
    if (_engine == nullptr) throw EngineException('metro_create failed');
    final count = _soundCount(_engine);
    _soundNames = [
      for (var i = 0; i < count; i++) _soundName(_engine, i).toDartString(),
    ];
    _pos = calloc<_NPosition>();
    if (openAudio) {
      _audio = _audioOpen(_engine, sampleRate);
      if (_audio == nullptr) {
        dispose();
        throw EngineException('Could not open the audio output device');
      }
    }
  }

  final int sampleRate;
  final DynamicLibrary _lib;
  late final Pointer<Void> _engine;
  Pointer<Void> _audio = nullptr;
  late final Pointer<_NPosition> _pos;
  late final List<String> _soundNames;
  bool _disposed = false;

  late final _create = _lib
      .lookupFunction<
        Pointer<Void> Function(Int32),
        Pointer<Void> Function(int)
      >('metro_create');
  late final _destroy = _lib
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('metro_destroy');
  late final _soundCount = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('metro_sound_count');
  late final _soundName = _lib
      .lookupFunction<
        Pointer<Utf8> Function(Pointer<Void>, Int32),
        Pointer<Utf8> Function(Pointer<Void>, int)
      >('metro_sound_name');
  late final _loadSound = _lib
      .lookupFunction<
        Int32 Function(
          Pointer<Void>,
          Pointer<Float>,
          Int32,
          Int32,
          Pointer<Utf8>,
        ),
        int Function(Pointer<Void>, Pointer<Float>, int, int, Pointer<Utf8>)
      >('metro_load_sound');
  late final _setAnchor = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Float),
        int Function(Pointer<Void>, int, double)
      >('metro_set_sound_anchor');
  late final _setVoice = _lib
      .lookupFunction<
        Int32 Function(
          Pointer<Void>,
          Int32,
          Float,
          Int32,
          Int32,
          Pointer<Int32>,
          Int32,
        ),
        int Function(Pointer<Void>, int, double, int, int, Pointer<Int32>, int)
      >('metro_set_voice');
  late final _setCues = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Float, Pointer<Int32>, Int32),
        int Function(Pointer<Void>, int, double, Pointer<Int32>, int)
      >('metro_set_cues');
  late final _previewCue = _lib
      .lookupFunction<
        Void Function(Pointer<Void>, Int32),
        void Function(Pointer<Void>, int)
      >('metro_preview_cue');
  late final _previewVoice = _lib
      .lookupFunction<
        Void Function(Pointer<Void>, Int32),
        void Function(Pointer<Void>, int)
      >('metro_preview_voice');
  late final _setDrumKit = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<Int32>, Int32),
        int Function(Pointer<Void>, Pointer<Int32>, int)
      >('metro_set_drum_kit');
  late final _setDrums = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int32, Float),
        int Function(Pointer<Void>, int, int, double)
      >('metro_set_drums');
  late final _setPattern = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int32, Int32, Pointer<Uint8>),
        int Function(Pointer<Void>, int, int, int, Pointer<Uint8>)
      >('metro_set_pattern');
  late final _setSectionDrums = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int32, Int32),
        int Function(Pointer<Void>, int, int, int)
      >('metro_set_section_drums');
  late final _previewDrum = _lib
      .lookupFunction<
        Void Function(Pointer<Void>, Int32, Int32),
        void Function(Pointer<Void>, int, int)
      >('metro_preview_drum');
  late final _setRole = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Int32, Int32, Float, Float, Float),
        int Function(Pointer<Void>, int, int, double, double, double)
      >('metro_set_role');
  late final _setSong = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>, Pointer<_NSection>, Int32, Int32),
        int Function(Pointer<Void>, Pointer<_NSection>, int, int)
      >('metro_set_song');
  late final _preview = _lib
      .lookupFunction<
        Void Function(Pointer<Void>, Int32),
        void Function(Pointer<Void>, int)
      >('metro_preview');
  late final _start = _lib
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('metro_start');
  late final _startAt = _lib
      .lookupFunction<
        Void Function(Pointer<Void>, Int32),
        void Function(Pointer<Void>, int)
      >('metro_start_at');
  late final _jumpTo = _lib
      .lookupFunction<
        Void Function(Pointer<Void>, Int32),
        void Function(Pointer<Void>, int)
      >('metro_jump_to');
  late final _stop = _lib
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('metro_stop');
  late final _isRunning = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('metro_is_running');
  late final _getPosition = _lib
      .lookupFunction<
        Void Function(Pointer<Void>, Pointer<_NPosition>),
        void Function(Pointer<Void>, Pointer<_NPosition>)
      >('metro_get_position');
  late final _exportAudio = _lib
      .lookupFunction<
        Int32 Function(
          Pointer<Void>,
          Pointer<Utf8>,
          Int32,
          Int32,
          Int32,
          Int32,
          Pointer<Int64>,
        ),
        int Function(
          Pointer<Void>,
          Pointer<Utf8>,
          int,
          int,
          int,
          int,
          Pointer<Int64>,
        )
      >('metro_export');
  late final _audioOpen = _lib
      .lookupFunction<
        Pointer<Void> Function(Pointer<Void>, Int32),
        Pointer<Void> Function(Pointer<Void>, int)
      >('metro_audio_open');
  late final _audioClose = _lib
      .lookupFunction<
        Void Function(Pointer<Void>),
        void Function(Pointer<Void>)
      >('metro_audio_close');
  late final _audioLatency = _lib
      .lookupFunction<
        Int32 Function(Pointer<Void>),
        int Function(Pointer<Void>)
      >('metro_audio_latency_ms');

  @override
  List<String> get soundNames => _soundNames;

  @override
  int loadSound(String name, Float32List samples, int sampleRate) {
    final buf = calloc<Float>(samples.length);
    final cName = name.toNativeUtf8();
    try {
      buf.asTypedList(samples.length).setAll(0, samples);
      final id = _loadSound(_engine, buf, samples.length, sampleRate, cName);
      if (id < 0) throw EngineException('Could not load sound "$name"');
      _soundNames.add(name);
      return id;
    } finally {
      calloc.free(buf);
      calloc.free(cName);
    }
  }

  @override
  void setSoundAnchor(int soundId, double anchorMs) {
    final rc = _setAnchor(_engine, soundId, anchorMs);
    if (rc != 0) throw EngineException('metro_set_sound_anchor failed ($rc)');
  }

  @override
  void setVoice({
    required bool enabled,
    required double gain,
    required bool muteClick,
    required List<int> wordIds,
    bool countInOnly = false,
  }) {
    final ids = calloc<Int32>(wordIds.isEmpty ? 1 : wordIds.length);
    try {
      for (var i = 0; i < wordIds.length; i++) {
        ids[i] = wordIds[i];
      }
      final rc = _setVoice(
        _engine,
        enabled ? 1 : 0,
        gain,
        muteClick ? 1 : 0,
        countInOnly ? 1 : 0,
        ids,
        wordIds.length,
      );
      if (rc != 0) throw EngineException('metro_set_voice failed ($rc)');
    } finally {
      calloc.free(ids);
    }
  }

  @override
  void setCues({
    required bool enabled,
    required double gain,
    required List<int> wordIds,
  }) {
    final ids = calloc<Int32>(wordIds.isEmpty ? 1 : wordIds.length);
    try {
      for (var i = 0; i < wordIds.length; i++) {
        ids[i] = wordIds[i];
      }
      final rc = _setCues(_engine, enabled ? 1 : 0, gain, ids, wordIds.length);
      if (rc != 0) throw EngineException('metro_set_cues failed ($rc)');
    } finally {
      calloc.free(ids);
    }
  }

  @override
  void previewCue(CueWord cue) => _previewCue(_engine, cue.index);

  @override
  void previewVoice(int wordIndex) => _previewVoice(_engine, wordIndex);

  @override
  void setDrumKit(List<int> soundIds) {
    final ids = calloc<Int32>(soundIds.isEmpty ? 1 : soundIds.length);
    try {
      for (var i = 0; i < soundIds.length; i++) {
        ids[i] = soundIds[i];
      }
      final rc = _setDrumKit(_engine, ids, soundIds.length);
      if (rc != 0) throw EngineException('metro_set_drum_kit failed ($rc)');
    } finally {
      calloc.free(ids);
    }
  }

  @override
  void setDrums({required bool enabled, required bool clickOn, double gain = 1}) {
    final rc = _setDrums(_engine, enabled ? 1 : 0, clickOn ? 1 : 0, gain);
    if (rc != 0) throw EngineException('metro_set_drums failed ($rc)');
  }

  @override
  void setPattern(int id, int stepsPerBeat, int steps, Uint8List grid) {
    final buf = calloc<Uint8>(grid.isEmpty ? 1 : grid.length);
    try {
      buf.asTypedList(grid.length).setAll(0, grid);
      final rc = _setPattern(_engine, id, stepsPerBeat, steps, buf);
      if (rc != 0) throw EngineException('metro_set_pattern failed ($rc)');
    } finally {
      calloc.free(buf);
    }
  }

  @override
  void setSectionDrums(int section, int pattern, int fillPattern) {
    final rc = _setSectionDrums(_engine, section, pattern, fillPattern);
    if (rc != 0) throw EngineException('metro_set_section_drums failed ($rc)');
  }

  @override
  void previewDrum(Drum drum, int strength) => _previewDrum(_engine, drum.index, strength);

  @override
  void setRole(SoundRole role, RoleSettings s) {
    final rc = _setRole(
      _engine,
      role.index,
      s.soundId,
      s.semitones,
      s.decayMs,
      s.gain,
    );
    if (rc != 0) throw EngineException('metro_set_role failed ($rc)');
  }

  @override
  void setSong(List<Section> sections, {bool loop = false}) {
    if (sections.isEmpty)
      throw EngineException('A song needs at least one section');
    final arr = calloc<_NSection>(sections.length);
    try {
      for (var i = 0; i < sections.length; i++) {
        final s = sections[i];
        final n = arr[i];
        n.bars = s.bars;
        n.bpmStart = s.bpmStart;
        n.bpmEnd = s.bpmEnd;
        n.num = s.num;
        n.den = s.den;
        n.subdiv = s.subdiv;
        n.countInBars = s.countInBars;
        final g = s.groups.length > _maxGroups ? const <int>[] : s.groups;
        n.cue = s.cue == null ? 0 : s.cue!.index + 1;
        n.groupCount = g.length;
        for (var k = 0; k < g.length; k++) {
          n.groups[k] = g[k];
        }
      }
      final rc = _setSong(_engine, arr, sections.length, loop ? 1 : 0);
      if (rc != 0) throw EngineException('metro_set_song failed ($rc)');
    } finally {
      calloc.free(arr);
    }
  }

  @override
  void start() => _start(_engine);

  @override
  void startAt(int section) => _startAt(_engine, section);

  @override
  void jumpTo(int section) => _jumpTo(_engine, section);

  @override
  void stop() => _stop(_engine);

  @override
  bool get isRunning => _isRunning(_engine) != 0;

  @override
  void preview(SoundRole role) => _preview(_engine, role.index);

  @override
  Position position() {
    _getPosition(_engine, _pos);
    final p = _pos.ref;
    return Position(
      section: p.section,
      bar: p.bar,
      beat: p.beat,
      countIn: p.countIn != 0,
      finished: p.finished != 0,
      bpm: p.bpm,
    );
  }

  @override
  int exportWav(String path, {int bits = 16}) =>
      exportAudio(path, format: AudioFileFormat.wav, bits: bits);

  @override
  int exportAudio(
    String path, {
    required AudioFileFormat format,
    required int bits,
    int sampleRate = 48000,
    int channels = 2,
  }) {
    final cPath = path.toNativeUtf8();
    final frames = calloc<Int64>();
    try {
      final rc = _exportAudio(
        _engine,
        cPath,
        format.index,
        bits,
        sampleRate,
        channels,
        frames,
      );
      if (rc != 0) {
        throw EngineException(switch (rc) {
          -1 => 'The song is empty',
          -2 => 'Endless songs cannot be exported - set a number of bars',
          -3 => 'The song is too long to export',
          -4 => 'Could not write the file',
          -5 => 'That bit depth is not available for this format',
          -6 => 'Unsupported sample rate or channel count',
          _ => 'Export failed ($rc)',
        });
      }
      return frames.value;
    } finally {
      calloc.free(cPath);
      calloc.free(frames);
    }
  }

  @override
  int get latencyMs => _audio == nullptr ? 0 : _audioLatency(_audio);

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    if (_audio != nullptr) _audioClose(_audio); // stops the callback first
    if (_engine != nullptr) _destroy(_engine);
    calloc.free(_pos);
  }
}
