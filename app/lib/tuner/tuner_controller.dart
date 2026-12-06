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
    this.holdTime = const Duration(milliseconds: 2500),
    Duration Function()? clock,
  }) : _repo = settings ?? MemoryTunerSettingsRepository() {
    _now = clock ?? () => _stopwatch.elapsed;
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

  // ---- steadiness: what the tuner trusts
  //
  // A string that rings out fades into the room, and hum, rumble and noise can look like a
  // clean tone to a pitch detector. So the tuner learns how loud the room is, and only follows
  // sound that is clearly louder than that.

  /// A note is followed only while it is this many times louder than the room (about 9.5 dB).
  static const snrFactor = 3.0;

  /// ... and never when it is quieter than this (RMS, full scale = 1).
  static const absoluteGate = 0.0035;

  /// The room's level is never taken to be louder than this.
  static const ambientCap = 0.03;

  /// The first readings after opening the tuner only learn how loud the room is.
  static const warmUpTicks = 12;

  /// Once a note has faded to this fraction of its loudest it is "ringing out".
  static const tailFraction = 0.07;

  /// The pick's first moments are not shown (the string is still settling).
  static const attackHold = Duration(milliseconds: 140);

  /// A reading this close to what is on screen is the same note, and is smoothed in.
  static const sameNoteCents = 45.0;

  /// When no new reading has been accepted for this long, the display is marked as held.
  static const heldAfter = Duration(milliseconds: 350);

  late final Future<void> _loaded;
  TunerSettings _settings = const TunerSettings();
  TunerStatus _status = TunerStatus.idle;
  Timer? _timer;
  bool _active = false;
  int? _locked;
  int? _autoTarget;
  double? _logHz; // smoothed log of the frequency
  final List<double> _recent = []; // log frequencies accepted for the note on screen
  double? _ambient; // how loud the room is when no string rings
  double _prevLevel = 0;
  bool _inNote = false; // a string is ringing (clearly louder than the room)
  double _peak = 0; // the loudest this note has been
  int _attackUntilMs = 0;
  int _attackSerial = 0; // counts plucks
  int _shownSerial = 0; // the pluck the note on screen belongs to
  int _lastAcceptMs = -1000000;
  double? _pendingLog; // a different pitch waiting to be confirmed
  int _pendingCount = 0;
  bool _wasHeld = false;
  int _noDataTicks = 0; // readings in a row with a level of exactly 0
  int _warmTicks = 0; // readings spent learning the room before any note is trusted
  double _warmMin = double.infinity;
  double _level = 0;
  bool _fine = false;
  late final Duration Function() _now;
  final Stopwatch _stopwatch = Stopwatch()..start();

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

  /// True while the reading on screen is the last good one, not a live one: the string has
  /// faded (or is covered by noise) and the tuner is waiting for a new, clearer pluck.
  bool get held => _logHz != null && _now().inMilliseconds - _lastAcceptMs > heldAfter.inMilliseconds;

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
    _ambient = null;
    _prevLevel = 0;
    _inNote = false;
    _peak = 0;
    _pendingLog = null;
    _pendingCount = 0;
    _wasHeld = false;
    _warmTicks = 0;
    _warmMin = double.infinity;
    _noDataTicks = 0;
  }

  /// One reading, as the timer does every [pollInterval] (for tests with a fake clock).
  @visibleForTesting
  void tick() => _tick();

  void _tick() {
    final r = source.read();
    final nowMs = _now().inMilliseconds;
    final level = r.level;
    var changed = false;
    if ((level - _level).abs() > 0.004) {
      _level = level;
      changed = true;
    }

    // The detector reports a level of exactly 0 until it has heard enough: no data yet.
    // (A microphone that stays at exactly 0 is dead silence: after a while that counts.)
    _noDataTicks = level == 0 ? _noDataTicks + 1 : 0;
    if (level == 0 && _ambient == null && _noDataTicks < 10) {
      if (changed) notifyListeners();
      return;
    }

    // The room: learned while no string rings, so hum and noise are not taken for a note.
    // The first half second is spent only listening (the quietest moment counts, so a pluck
    // right at the start does not pass for the room).
    if (_warmTicks < warmUpTicks) {
      _warmTicks++;
      _warmMin = math.min(_warmMin, level);
      _ambient = math.min(_warmMin, ambientCap);
      _prevLevel = level;
      if (changed) notifyListeners();
      return;
    }
    final amb = _ambient!;
    if (!_inNote && level <= _prevLevel * 1.5 + 0.001) {
      // not a pluck: drift towards the room's level, up or down
      _ambient = math.min(ambientCap, amb + 0.08 * (level - amb));
    }
    final gate = math.max(absoluteGate, snrFactor * _ambient!);

    // A pluck is a sudden rise in level; a note rings until it fades to the room.
    final rising = level > gate && level > _prevLevel * 1.5 + 0.001;
    if (!_inNote) {
      if (level >= gate) {
        _inNote = true;
        _peak = level;
        if (rising) {
          _attackUntilMs = nowMs + attackHold.inMilliseconds;
          _attackSerial++;
        }
      }
    } else if (rising) {
      _peak = level; // plucked again while the last note still rang
      _attackUntilMs = nowMs + attackHold.inMilliseconds;
      _attackSerial++;
    } else {
      if (nowMs < _attackUntilMs + 120) _peak = math.max(_peak, level); // still climbing
      if (level < 0.8 * gate || level < tailFraction * _peak) _inNote = false;
    }
    _prevLevel = level;

    final usable = _inNote &&
        nowMs >= _attackUntilMs &&
        r.valid &&
        r.clarity >= minClarity &&
        r.frequency > 0;
    if (usable) {
      if (_accept(math.log(r.frequency), level, nowMs)) changed = true;
    } else if (_logHz != null && nowMs - _lastAcceptMs > holdTime.inMilliseconds) {
      _logHz = null; // nothing usable for a long time: let the display go
      _recent.clear();
      _autoTarget = null;
      _fine = false;
      _pendingLog = null;
      changed = true;
    }
    final held = this.held;
    if (held != _wasHeld) {
      _wasHeld = held;
      changed = true;
    }
    if (changed) notifyListeners();
  }

  /// A new pitch is waiting: true once it has been heard [need] times running.
  bool _confirm(double lf, int need) {
    final p = _pendingLog;
    if (p != null && (lf - p).abs() * 1200 / math.ln2 <= 30) {
      _pendingLog = (p + lf) / 2;
      _pendingCount++;
    } else {
      _pendingLog = lf;
      _pendingCount = 1;
    }
    return _pendingCount >= need;
  }

  void _show(double lf, int nowMs) {
    _recent
      ..clear()
      ..add(lf);
    _logHz = lf;
    _lastAcceptMs = nowMs;
    _shownSerial = _attackSerial;
    _pendingLog = null;
    _pendingCount = 0;
    _chooseTarget();
  }

  /// Offers a reading (log of Hz). Returns whether the display changed.
  bool _accept(double lf, double level, int nowMs) {
    final shown = _logHz;
    if (shown == null) {
      // nothing on screen yet: wait until the same pitch has been heard three times running
      if (!_confirm(lf, 3)) return false;
      _show(_pendingLog ?? lf, nowMs);
      return true;
    }
    final cents = (lf - shown).abs() * 1200 / math.ln2;
    if (cents <= sameNoteCents) {
      // the same note: the middle of the last five readings, eased in, so the digits are readable
      _pendingLog = null;
      _pendingCount = 0;
      _recent.add(lf);
      if (_recent.length > 5) _recent.removeAt(0);
      final sorted = [..._recent]..sort();
      final mid = sorted[sorted.length ~/ 2];
      _logHz = shown + 0.4 * (mid - shown);
      _lastAcceptMs = nowMs;
      _chooseTarget();
      return true;
    }
    // A different pitch from what is on screen: a new string, or a glitch. After a fresh
    // pluck a few confirming readings are enough. Without one (the string is just ringing
    // out), it takes many, and only while the sound is still strong: a fading tail must not
    // be allowed to wander off to hum.
    final fresh = _attackSerial != _shownSerial;
    if (!fresh && level < 0.4 * _peak) {
      _pendingLog = null;
      _pendingCount = 0;
      return false;
    }
    if (!_confirm(lf, fresh ? 3 : 8)) return false;
    _show(_pendingLog ?? lf, nowMs);
    return true;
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
