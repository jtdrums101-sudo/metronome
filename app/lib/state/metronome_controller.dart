import 'dart:async';

import 'package:flutter/foundation.dart';

import '../engine/metro_engine.dart';
import '../engine/models.dart';
import '../engine/sound_library.dart';
import 'meter.dart';

const minBpm = 20;
const maxBpm = 300;

/// Holds the live metronome settings and keeps the engine in sync.
class MetronomeController extends ChangeNotifier {
  MetronomeController(this.engine, this.library)
      : _defaults = defaultRolesFor(library) {
    _roles = Map.of(_defaults);
    for (final e in _roles.entries) {
      engine.setRole(e.key, e.value);
    }
    _pushSong();
  }

  final MetroEngine engine;
  final SoundLibrary library;
  final Map<SoundRole, RoleSettings> _defaults;

  int _bpm = 120;
  int _num = 4;
  int _den = 4;
  int _subdiv = 1;
  List<int> _groups = const [];
  bool _countInEnabled = false;
  int _countInBars = 1;
  bool _playing = false;
  Position _pos = const Position();
  late final Map<SoundRole, RoleSettings> _roles;
  final List<DateTime> _taps = [];
  Timer? _poll;

  int get bpm => _bpm;
  int get num => _num;
  int get den => _den;
  int get subdiv => _subdiv;
  List<int> get groups => _groups;
  bool get countInEnabled => _countInEnabled;
  int get countInBars => _countInBars;
  bool get playing => _playing;
  Position get position => _pos;
  RoleSettings role(SoundRole r) => _roles[r]!;
  RoleSettings defaultFor(SoundRole r) => _defaults[r]!;

  // ---- tempo

  void setBpm(int value) {
    final v = value.clamp(minBpm, maxBpm);
    if (v == _bpm) return;
    _bpm = v;
    _changed();
  }

  void nudgeBpm(int delta) => setBpm(_bpm + delta);

  /// Call on each tap; the average of recent intervals sets the tempo.
  void tapTempo([DateTime? now]) {
    final t = now ?? DateTime.now();
    if (_taps.isNotEmpty && t.difference(_taps.last).inMilliseconds > 2000) {
      _taps.clear(); // a long pause starts a new measurement
    }
    _taps.add(t);
    if (_taps.length > 6) _taps.removeAt(0);
    if (_taps.length >= 2) {
      final span = _taps.last.difference(_taps.first).inMilliseconds;
      final avg = span / (_taps.length - 1);
      if (avg > 0) setBpm((60000 / avg).round());
    }
  }

  // ---- meter

  void setSignature(int num, int den) {
    _num = num.clamp(1, 16);
    _den = allowedDenominators.contains(den) ? den : 4;
    final opts = groupingOptions(_num, _den);
    _groups = opts.isEmpty ? const [] : opts.first;
    _changed();
  }

  void setNumerator(int num) => setSignature(num, _den);
  void setDenominator(int den) => setSignature(_num, den);

  void setGroups(List<int> groups) {
    _groups = groups;
    _changed();
  }

  void setSubdivision(int n) {
    _subdiv = n.clamp(1, 8);
    _changed();
  }

  // ---- count-in

  void setCountInEnabled(bool on) {
    _countInEnabled = on;
    _changed();
  }

  void setCountInBars(int bars) {
    _countInBars = bars.clamp(1, 8);
    _changed();
  }

  // ---- sounds

  void updateRole(SoundRole r, RoleSettings s) {
    _roles[r] = s;
    engine.setRole(r, s);
    notifyListeners();
  }

  void previewRole(SoundRole r) => engine.preview(r);

  // ---- transport

  void togglePlay() => _playing ? stop() : play();

  void play() {
    _pushSong();
    engine.start();
    _playing = true;
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 30), (_) => _tick());
    notifyListeners();
  }

  void stop() {
    engine.stop();
    _playing = false;
    _poll?.cancel();
    _poll = null;
    _pos = const Position();
    notifyListeners();
  }

  void _tick() {
    final p = engine.position();
    if (p != _pos) {
      _pos = p;
      notifyListeners();
    }
  }

  void _changed() {
    _pushSong();
    notifyListeners();
  }

  void _pushSong() {
    engine.setSong([
      Section(
        bars: 0, // endless until stopped
        bpmStart: _bpm.toDouble(),
        num: _num,
        den: _den,
        subdiv: _subdiv,
        countInBars: _countInEnabled ? _countInBars : 0,
        groups: _groups,
      ),
    ]);
  }

  @override
  void dispose() {
    _poll?.cancel();
    engine.stop();
    engine.dispose();
    super.dispose();
  }
}
