import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';

import 'mic_permission.dart';
import 'pitch_source.dart';
import 'tuner_settings.dart';
import 'tunings.dart';

enum TunerStatus {
  /// Not listening (the tuner tab is not open).
  idle,

  /// Waiting for the system's microphone question.
  asking,

  /// Listening for a string.
  listening,

  /// The user said no; they can be asked again.
  denied,

  /// The user said "don't ask again".
  blocked,

  /// There is no usable input.
  noInput,
}

/// Listens for a string and tells how far from its target note it is, to hundredths
/// of a cent. The pitch itself comes from the C++ core ([PitchSource]); this class
/// chooses the target string, steadies the display and remembers the settings.
class TunerController extends ChangeNotifier {
  TunerController({
    required this.source,
    required this.permission,
    TunerSettingsRepository? settings,
    this.pollInterval = const Duration(milliseconds: 40),
    this.holdTime = const Duration(milliseconds: 900),
  }) : _repo = settings ?? MemoryTunerSettingsRepository() {
    _loaded = _repo.load().then((s) {
      _settings = s;
      notifyListeners();
    });
  }

  final PitchSource source;
  final MicrophonePermission permission;
  final TunerSettingsRepository _repo;
  final Duration pollInterval;

  /// How long the last note stays on screen after the string stops sounding.
  final Duration holdTime;

  /// Within this many cents counts as in tune.
  static const inTuneCents = 1.0;

  /// A reading must be at least this clear to be shown.
  static const minClarity = 0.85;

  late final Future<void> _loaded;
  TunerSettings _settings = const TunerSettings();
  TunerStatus _status = TunerStatus.idle;
  Timer? _timer;
  bool _active = false;
  int? _locked;
  int? _autoTarget;
  double? _logHz; // smoothed log of the frequency
  final List<double> _recent = [];
  DateTime _lastSignal = DateTime.fromMillisecondsSinceEpoch(0);
  double _level = 0;
  bool _fine = false;
  Stopwatch _clock = Stopwatch()..start();

  /// Completes when the saved settings have been read.
  Future<void> get ready => _loaded;

  TunerStatus get status => _status;
  Tuning get tuning => tuningById(_settings.tuningId);
  double get referenceHz => _settings.referenceHz;

  /// The string the user chose to tune, or null for "work it out from what I play".
  int? get lockedString => _locked;

  /// The string the display is about (the chosen one, or the nearest to what is heard).
  int? get targetString => _locked ?? (hasSignal ? _autoTarget : null);

  /// Frequency of the string's target note, with the chosen A4 reference.
  double targetFrequency(int string) =>
      frequencyOfMidi(tuning.notes[string], referenceHz: referenceHz);

  bool get hasSignal => _logHz != null;

  /// What is heard, in Hz (null when no string is sounding).
  double? get frequency => _logHz == null ? null : math.exp(_logHz!);

  /// How far above (+) or below (-) the target note, in cents.
  double? get cents {
    final f = frequency, t = targetString;
    if (f == null || t == null) return null;
    return centsBetween(f, targetFrequency(t));
  }

  bool get inTune => cents != null && cents!.abs() <= inTuneCents;

  /// Loudness of the input, 0..1, for the level bar (also shows when nothing is pitched).
  double get level => _level;

  /// While within about 10 cents of the target the gauge zooms in to +-10 cents.
  bool get fineMode => _fine;

  // ---- listening

  bool get listening => _active;

  /// Starts listening (asks for the microphone first when needed).
  Future<void> start() async {
    if (_active) return;
    _active = true;
    await _loaded;
    if (!_active) return;
    _status = TunerStatus.asking;
    notifyListeners();
    final access = await permission.request();
    if (!_active) return; // closed while the system was asking
    if (access != MicAccess.granted) {
      _active = false;
      _status = access == MicAccess.blocked ? TunerStatus.blocked : TunerStatus.denied;
      notifyListeners();
      return;
    }
    if (!source.start()) {
      _active = false;
      _status = TunerStatus.noInput;
      notifyListeners();
      return;
    }
    _clearReading();
    _status = TunerStatus.listening;
    _timer = Timer.periodic(pollInterval, (_) => _tick());
    notifyListeners();
  }

  void stop() {
    _timer?.cancel();
    _timer = null;
    if (_active || _status != TunerStatus.idle) {
      _active = false;
      source.stop();
      _clearReading();
      _status = TunerStatus.idle;
      notifyListeners();
    }
  }

  Future<void> openSystemSettings() => permission.openSettings();

  void _clearReading() {
    _logHz = null;
    _recent.clear();
    _autoTarget = null;
    _fine = false;
    _level = 0;
  }

  void _tick() {
    final r = source.read();
    final now = _clock.elapsed;
    var changed = false;
    if ((r.level - _level).abs() > 0.004) {
      _level = r.level;
      changed = true;
    }
    if (r.valid && r.clarity >= minClarity && r.frequency > 0) {
      _lastSignal = DateTime.fromMillisecondsSinceEpoch(now.inMilliseconds);
      // the middle of the last three: one stray reading cannot move the needle
      _recent.add(r.frequency);
      if (_recent.length > 3) _recent.removeAt(0);
      final sorted = [..._recent]..sort();
      final f = sorted[sorted.length ~/ 2];
      final lf = math.log(f);
      final prev = _logHz;
      if (prev == null || (lf - prev).abs() > 0.0173) {
        _logHz = lf; // a new note (or the first): jump straight to it
      } else {
        _logHz = prev + 0.5 * (lf - prev); // same note: ease, so the digits are readable
      }
      _chooseTarget();
      changed = true;
    } else if (_logHz != null &&
        now.inMilliseconds - _lastSignal.millisecondsSinceEpoch > holdTime.inMilliseconds) {
      _logHz = null;
      _recent.clear();
      _autoTarget = null;
      _fine = false;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  void _chooseTarget() {
    final f = math.exp(_logHz!);
    final n = tuning.stringCount;
    var best = 0;
    var bestAbs = double.infinity;
    for (var i = 0; i < n; i++) {
      final a = centsBetween(f, targetFrequency(i)).abs();
      if (a < bestAbs) {
        bestAbs = a;
        best = i;
      }
    }
    final prev = _autoTarget;
    // stay on the current string unless another is clearly nearer (no flicker halfway)
    if (prev != null && prev < n && centsBetween(f, targetFrequency(prev)).abs() <= bestAbs + 30) {
      best = prev;
    }
    _autoTarget = best;
    final c = centsBetween(f, targetFrequency(_locked ?? best)).abs();
    if (_fine) {
      if (c > 12) _fine = false;
    } else if (c < 8) {
      _fine = true;
    }
  }

  // ---- choices

  void lockString(int? index) {
    final n = tuning.stringCount;
    _locked = (index != null && index >= 0 && index < n) ? index : null;
    if (hasSignal) _chooseTarget();
    notifyListeners();
  }

  void setTuning(Tuning t) {
    if (t.id == _settings.tuningId) return;
    _settings = _settings.copyWith(tuningId: t.id);
    _locked = null;
    _autoTarget = null;
    if (hasSignal) _chooseTarget();
    _save();
    notifyListeners();
  }

  /// A4 in Hz, 415 to 466 (440 is the usual one).
  void setReferenceHz(double hz) {
    final v = (hz * 10).round() / 10;
    _settings = _settings.copyWith(referenceHz: v);
    if (hasSignal) _chooseTarget();
    _save();
    notifyListeners();
  }

  void _save() => unawaited(_repo.save(_settings));

  @override
  void dispose() {
    _timer?.cancel();
    source.stop();
    super.dispose();
  }
}
