import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';

import '../engine/ffi_engine.dart' show openCoreLibrary;

/// What the tuner heard in the last fraction of a second.
class PitchReading {
  const PitchReading({this.valid = false, this.frequency = 0, this.clarity = 0, this.level = 0});

  /// A clear, pitched tone was found.
  final bool valid;

  /// Hz (0 when not valid).
  final double frequency;

  /// 0..1: how clean and periodic the tone is.
  final double clarity;

  /// 0..1: loudness (RMS) of the analysed block, even when no pitch was found.
  final double level;
}

/// Where the tuner gets its pitch from: the microphone in the app, a fake in tests.
abstract class PitchSource {
  /// Opens the input. False if there is no input or it could not be opened.
  bool start();

  /// Closes the input.
  void stop();

  /// The newest result. Cheap enough to call about 25 times a second.
  PitchReading read();

  void dispose();
}

final class _NPitch extends Struct {
  @Int32()
  external int valid;
  @Double()
  external double frequency;
  @Float()
  external double clarity;
  @Float()
  external double level;
}

/// Pitch detection in the C++ core, fed by the microphone (or, for tests, by [feed]).
class FfiPitchSource implements PitchSource {
  FfiPitchSource({this.sampleRate = 48000, String? libraryPath})
      : _lib = openCoreLibrary(libraryPath) {
    _tuner = _create(sampleRate);
    if (_tuner == nullptr) throw StateError('Could not create the tuner');
    _out = calloc<_NPitch>();
  }

  final int sampleRate;
  final DynamicLibrary _lib;
  late final Pointer<Void> _tuner;
  late final Pointer<_NPitch> _out;
  Pointer<Void> _capture = nullptr;
  bool _disposed = false;

  late final _create = _lib.lookupFunction<Pointer<Void> Function(Int32),
      Pointer<Void> Function(int)>('metro_tuner_create');
  late final _destroy = _lib.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('metro_tuner_destroy');
  late final _feed = _lib.lookupFunction<
      Void Function(Pointer<Void>, Pointer<Float>, Int32),
      void Function(Pointer<Void>, Pointer<Float>, int)>('metro_tuner_feed');
  late final _reset = _lib.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('metro_tuner_reset');
  late final _analyze = _lib.lookupFunction<
      Void Function(Pointer<Void>, Pointer<_NPitch>),
      void Function(Pointer<Void>, Pointer<_NPitch>)>('metro_tuner_analyze');
  late final _open = _lib.lookupFunction<Pointer<Void> Function(Pointer<Void>),
      Pointer<Void> Function(Pointer<Void>)>('metro_capture_open');
  late final _close = _lib.lookupFunction<Void Function(Pointer<Void>),
      void Function(Pointer<Void>)>('metro_capture_close');

  @override
  bool start() {
    if (_capture != nullptr) return true;
    _reset(_tuner);
    _capture = _open(_tuner);
    return _capture != nullptr;
  }

  @override
  void stop() {
    if (_capture == nullptr) return;
    _close(_capture);
    _capture = nullptr;
  }

  /// Hands samples to the detector as if they came from the microphone (tests).
  @visibleForTesting
  void feed(Float32List samples) {
    final p = calloc<Float>(samples.length);
    p.asTypedList(samples.length).setAll(0, samples);
    _feed(_tuner, p, samples.length);
    calloc.free(p);
  }

  @override
  PitchReading read() {
    _analyze(_tuner, _out);
    final o = _out.ref;
    return PitchReading(
      valid: o.valid != 0,
      frequency: o.frequency,
      clarity: o.clarity,
      level: o.level,
    );
  }

  @override
  void dispose() {
    if (_disposed) return;
    _disposed = true;
    stop();
    _destroy(_tuner);
    calloc.free(_out);
  }
}

/// A source you control from a test.
class FakePitchSource implements PitchSource {
  /// By default a quiet room: no pitch, a little noise.
  PitchReading reading = const PitchReading(level: 0.001);
  bool canStart = true;
  bool running = false;
  int startCount = 0;
  bool disposed = false;

  void hear(double frequency, {double clarity = 0.97, double level = 0.2}) =>
      reading = PitchReading(valid: true, frequency: frequency, clarity: clarity, level: level);

  void silence() => reading = const PitchReading(level: 0.001);

  @override
  bool start() {
    startCount++;
    running = canStart;
    return canStart;
  }

  @override
  void stop() => running = false;

  @override
  PitchReading read() => reading;

  @override
  void dispose() => disposed = true;
}
