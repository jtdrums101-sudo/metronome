import 'dart:async';

import 'package:flutter/foundation.dart';

import '../drums/drum.dart';
import '../drums/drum_kit.dart';
import '../drums/groove_library.dart';
import '../engine/metro_engine.dart';
import '../engine/models.dart';
import '../engine/sound_library.dart';
import '../export/export_options.dart';
import '../platform/playback_keeper.dart';
import '../songs/song.dart';
import 'meter.dart';
import 'settings_repository.dart';

double? _asDouble(Object? v) => v is num ? v.toDouble() : null;

const minBpm = 20;
const maxBpm = 300;

/// Holds the live metronome settings and keeps the engine in sync.
class MetronomeController extends ChangeNotifier {
  MetronomeController(
    this.engine,
    this.library, {
    this.voice = const VoiceLibrary([]),
    this.cues = const CueLibrary([]),
    this.drumKit = DrumKit.none,
    GrooveLibrary? grooves,
    this.keeper = const NoopPlaybackKeeper(),
    this.settings,
  })  : grooves = grooves ?? GrooveLibrary(),
        _defaults = defaultRolesFor(library) {
    _roles = Map.of(_defaults);
    for (final e in _roles.entries) {
      engine.setRole(e.key, e.value);
    }
    if (drumKit.available) engine.setDrumKit(drumKit.soundIds);
    _pushVoice();
    _pushCues();
    _pushSong();
    keeper.onCommand = _onBannerCommand;
  }

  /// Tempo step of the notification banner's buttons.
  static const bannerTempoStep = 1;

  void _onBannerCommand(String command) {
    switch (command) {
      case 'stop':
        if (_playing) stop();
        notifyListeners();
      case 'tempoDown':
        if (_playing && _activeSong == null) nudgeBpm(-bannerTempoStep);
      case 'tempoUp':
        if (_playing && _activeSong == null) nudgeBpm(bannerTempoStep);
    }
  }

  /// Shows the current state in the notification banner (live metronome: with the tempo).
  void _updateBanner() {
    final song = _activeSong;
    unawaited(keeper.start(
      label: song != null ? 'Playing ${song.name}' : 'MetronomeX is running',
      bpm: song == null ? _bpm : null,
    ));
  }

  final MetroEngine engine;
  final SoundLibrary library;
  final VoiceLibrary voice;
  final CueLibrary cues;
  final DrumKit drumKit;

  /// The built-in and the user's own drum grooves.
  final GrooveLibrary grooves;

  /// Keeps playback alive in the background (Android foreground service).
  final PlaybackKeeper keeper;

  /// Where the user's choices are saved; null = not saved (tests).
  final SettingsRepository? settings;
  final Map<SoundRole, RoleSettings> _defaults;

  int _bpm = 120;
  int _num = 4;
  int _den = 4;
  int _subdiv = 1;
  List<int> _groups = const [];
  bool _countInEnabled = false;
  int _countInBars = 1;
  bool _playing = false;
  Song?
  _activeSong; // non-null while a song (not the live metronome) is playing
  bool _voiceEnabled = false;
  double _voiceGain = 1.0;
  bool _clickMuted = false;
  bool _voiceCountInOnly = false;
  bool _cuesEnabled = true;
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
  Song? get activeSong => _activeSong;
  bool get voiceAvailable => voice.available;
  bool get voiceEnabled => _voiceEnabled;
  double get voiceGain => _voiceGain;
  bool get clickMuted => _clickMuted;

  /// The voice counts during the count-in only, not while the song plays.
  bool get voiceCountInOnly => _voiceCountInOnly;
  bool get cuesAvailable => cues.available;
  bool get cuesEnabled => _cuesEnabled;
  Position get position => _pos;

  /// The section a jump is waiting to start at the end of the current bar, or null.
  int? get pendingSection => _pendingSection;
  RoleSettings role(SoundRole r) => _roles[r]!;
  RoleSettings defaultFor(SoundRole r) => _defaults[r]!;

  // ---- tempo

  void setBpm(int value) {
    final v = value.clamp(minBpm, maxBpm);
    if (v == _bpm) return;
    _bpm = v;
    _changed();
    if (_playing && _activeSong == null) _updateBanner();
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
    _groups = const []; // straight: only the first beat of the bar is accented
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

  // ---- voice count

  void setVoiceEnabled(bool on) {
    _voiceEnabled = on && voice.available;
    if (!_voiceEnabled) _clickMuted = false; // never leave the metronome silent
    _pushVoice();
    _persist();
    notifyListeners();
  }

  void setVoiceCountInOnly(bool on) {
    _voiceCountInOnly = on;
    _pushVoice();
    _persist();
    notifyListeners();
  }

  void setVoiceGain(double g) {
    _voiceGain = g.clamp(0.0, 1.5);
    _pushVoice();
    _pushCues();
    _persist();
    notifyListeners();
  }

  /// Announce song sections ("chorus", "break", ...) before they start.
  void setCuesEnabled(bool on) {
    _cuesEnabled = on;
    _pushCues();
    _persist();
    notifyListeners();
  }

  void previewCue(CueWord cue) => engine.previewCue(cue);

  void _pushCues() => engine.setCues(
    enabled: _cuesEnabled && cues.available,
    gain: _voiceGain,
    wordIds: cues.wordSoundIds,
  );

  /// Only has an effect while the voice count is on.
  void setClickMuted(bool muted) {
    _clickMuted = muted && _voiceEnabled;
    _pushVoice();
    _persist();
    notifyListeners();
  }

  void previewVoice() => engine.previewVoice(0);

  void _pushVoice() => engine.setVoice(
    enabled: _voiceEnabled,
    gain: _voiceGain,
    muteClick: _clickMuted,
    wordIds: voice.wordSoundIds,
    countInOnly: _voiceCountInOnly,
  );

  // ---- saved settings

  bool _restored = false;
  bool _saving = false;
  bool _saveAgain = false;
  ExportOptions _exportPrefs = const ExportOptions();

  /// The export choices (file type, sample rate, stereo / mono) the user made last.
  ExportOptions get exportPrefs => _exportPrefs;

  void setExportPrefs(ExportOptions o) {
    _exportPrefs = _exportPrefs.copyWith(
        format: o.format, sampleRate: o.sampleRate, mono: o.mono);
    _persist();
  }

  Map<String, dynamic> _toJson() => {
        'bpm': _bpm,
        'num': _num,
        'den': _den,
        'subdiv': _subdiv,
        'groups': _groups,
        'countInEnabled': _countInEnabled,
        'countInBars': _countInBars,
        'voiceEnabled': _voiceEnabled,
        'voiceGain': _voiceGain,
        'clickMuted': _clickMuted,
        'voiceCountInOnly': _voiceCountInOnly,
        'cuesEnabled': _cuesEnabled,
        'roles': {
          for (final e in _roles.entries)
            e.key.name: {
              'sound': library.byEngineId(e.value.soundId)?.slug,
              'semitones': e.value.semitones,
              'decayMs': e.value.decayMs,
              'gain': e.value.gain,
            },
        },
        'export': {
          'format': _exportPrefs.format.name,
          'sampleRate': _exportPrefs.sampleRate,
          'mono': _exportPrefs.mono,
        },
      };

  /// Saves the settings. Writes never overlap: a change made during a write is saved right
  /// after it. Does nothing until [restore] has run (so the defaults cannot overwrite
  /// what was saved) or when there is nowhere to save.
  void _persist() {
    final repo = settings;
    if (repo == null || !_restored) return;
    if (_saving) {
      _saveAgain = true;
      return;
    }
    _saving = true;
    unawaited(() async {
      try {
        do {
          _saveAgain = false;
          await repo.save(_toJson());
        } while (_saveAgain);
      } catch (e) {
        debugPrint('Could not save settings: $e');
      } finally {
        _saving = false;
      }
    }());
  }

  /// Loads the saved settings (call once at start-up). Anything missing or unreadable
  /// keeps its default.
  Future<void> restore() async {
    final repo = settings;
    if (repo == null) {
      _restored = true;
      return;
    }
    Map<String, dynamic> j;
    try {
      j = await repo.load();
    } catch (_) {
      j = {};
    }
    int? i(String k, int lo, int hi) => _asDouble(j[k])?.round().clamp(lo, hi);

    bool? b(String k) => j[k] is bool ? j[k] as bool : null;
    double? d(String k, double lo, double hi) => _asDouble(j[k])?.clamp(lo, hi);

    _bpm = i('bpm', minBpm, maxBpm) ?? _bpm;
    _num = i('num', 1, 16) ?? _num;
    final den = i('den', 1, 99);
    if (den != null && allowedDenominators.contains(den)) _den = den;
    _subdiv = i('subdiv', 1, 8) ?? _subdiv;
    final groups = j['groups'];
    if (groups is List && groups.every((g) => g is int) && groups.fold<int>(0, (a, g) => a + (g as int)) == _num) {
      _groups = [for (final g in groups) g as int];
    }
    _countInEnabled = b('countInEnabled') ?? _countInEnabled;
    _countInBars = i('countInBars', 1, 8) ?? _countInBars;
    _voiceEnabled = (b('voiceEnabled') ?? _voiceEnabled) && voice.available;
    _voiceGain = d('voiceGain', 0.0, 1.5) ?? _voiceGain;
    _clickMuted = (b('clickMuted') ?? _clickMuted) && _voiceEnabled;
    _voiceCountInOnly = b('voiceCountInOnly') ?? _voiceCountInOnly;
    _cuesEnabled = b('cuesEnabled') ?? _cuesEnabled;

    final roles = j['roles'];
    if (roles is Map) {
      for (final r in SoundRole.values) {
        final m = roles[r.name];
        if (m is! Map) continue;
        final entry = library.bySlug('${m['sound']}');
        final base = _roles[r]!;
        _roles[r] = RoleSettings(
          soundId: entry?.engineId ?? base.soundId,
          semitones: (_asDouble(m['semitones']) ?? base.semitones).clamp(-24.0, 24.0),
          decayMs: (_asDouble(m['decayMs']) ?? base.decayMs).clamp(0.0, 5000.0),
          gain: (_asDouble(m['gain']) ?? base.gain).clamp(0.0, 2.0),
        );
      }
    }
    final ex = j['export'];
    if (ex is Map) {
      final f = ExportFormat.values.where((x) => x.name == ex['format']);
      _exportPrefs = _exportPrefs.copyWith(
        format: f.isEmpty ? null : f.first,
        sampleRate: ex['sampleRate'] == 44100 || ex['sampleRate'] == 48000
            ? ex['sampleRate'] as int
            : null,
        mono: ex['mono'] is bool ? ex['mono'] as bool : null,
      );
    }

    for (final e in _roles.entries) {
      engine.setRole(e.key, e.value);
    }
    _pushVoice();
    _pushCues();
    if (_activeSong == null) _pushSong();
    _restored = true;
    notifyListeners();
  }

  // ---- export

  /// Renders [song] to an audio file at [path] with the engine and returns the
  /// frame count. Playback is stopped first; the live metronome, voice and cue
  /// settings are put back afterwards. Throws [EngineException].
  int renderSong(Song song, ExportOptions o, String path) {
    final fmt = o.format.audioFormat;
    if (fmt == null)
      throw EngineException('MIDI files are not rendered by the audio engine');
    if (_playing) stop();
    try {
      engine.setSong(song.toEngineSections(), loop: false);
      _pushDrums(song, include: o.includeDrums, clickOn: o.includeClick);
      engine.setVoice(
        enabled: o.includeVoice && voice.available,
        gain: _voiceGain,
        muteClick: !o.includeClick,
        wordIds: voice.wordSoundIds,
        countInOnly: _voiceCountInOnly,
      );
      engine.setCues(
        enabled: o.includeCues && cues.available,
        gain: _voiceGain,
        wordIds: cues.wordSoundIds,
      );
      return engine.exportAudio(
        path,
        format: fmt,
        bits: o.format.bits,
        sampleRate: o.sampleRate,
        channels: o.mono ? 1 : 2,
      );
    } finally {
      _pushVoice();
      _pushCues();
      _pushSong();
    }
  }

  // ---- sounds

  void updateRole(SoundRole r, RoleSettings s) {
    _roles[r] = s;
    engine.setRole(r, s);
    _persist();
    notifyListeners();
  }

  void previewRole(SoundRole r) => engine.preview(r);

  /// Plays one drum hit (strength 1..3) so you can hear a step you just switched on.
  void previewDrum(Drum drum, int strength) => engine.previewDrum(drum, strength);

  /// Sends the playing song's grooves to the engine again, after one was edited, so the
  /// change is heard straight away.
  void refreshDrums() {
    final song = _activeSong;
    if (song != null) _pushDrums(song);
  }

  // ---- transport

  void togglePlay() => _playing ? stop() : play();

  /// Plays the live metronome (tempo, meter, count-in from the Metronome tab).
  void play() {
    _activeSong = null;
    _pendingSection = null;
    if (_playing) engine.stop();
    _pushSong();
    _begin();
  }

  /// Plays a song section by section; the sound and voice settings still apply.
  /// [loop] overrides the song's own Repeat setting (a setlist plays each song once).
  ///
  /// [fromSection] starts at that section instead of the top, always with at least
  /// one bar of count-in (even if the section has none in a normal playthrough).
  void playSong(Song song, {bool? loop, int? fromSection}) {
    if (song.sections.isEmpty) return;
    if (_playing) engine.stop();
    _activeSong = song;
    _pendingSection = null;
    engine.setSong(song.toEngineSections(), loop: loop ?? song.loop);
    _pushDrums(song);
    _begin(fromSection: fromSection?.clamp(0, song.sections.length - 1));
  }

  int? _pendingSection;

  /// While a song plays: go to [section] when the current bar ends, with a count-in.
  void jumpToSection(int section) {
    final song = _activeSong;
    if (!_playing || song == null || song.sections.isEmpty) return;
    _pendingSection = section.clamp(0, song.sections.length - 1);
    engine.jumpTo(_pendingSection!);
    notifyListeners();
  }

  /// Next section (does nothing on the last one).
  void nextSection() {
    final song = _activeSong;
    if (song == null) return;
    final from = _pendingSection ?? _pos.section;
    if (from < song.sections.length - 1) jumpToSection(from + 1);
  }

  /// Restart the current section, or go to the previous one if it only just began
  /// (or a jump is already waiting).
  void previousSection() {
    if (_activeSong == null) return;
    final base = _pendingSection ?? _pos.section;
    final justBegan =
        _pendingSection != null || (_pos.bar == 0 && !_pos.countIn);
    jumpToSection(justBegan && base > 0 ? base - 1 : base);
  }

  /// Called when a song reaches its end by itself (not when you stop it).
  /// It runs just before playback is stopped.
  void Function(Song song)? onSongFinished;

  bool _holdBackground = false;

  /// While true the background service (Android) keeps running between songs,
  /// so a pause in a setlist cannot let the app be put to sleep.
  void holdBackground(bool hold) {
    if (_holdBackground == hold) return;
    _holdBackground = hold;
    if (!hold && !_playing) unawaited(keeper.stop());
  }

  void _begin({int? fromSection}) {
    if (fromSection != null) {
      engine.startAt(fromSection);
    } else {
      engine.start();
    }
    _updateBanner();
    _playing = true;
    _pos = const Position();
    _poll?.cancel();
    _poll = Timer.periodic(const Duration(milliseconds: 30), (_) => _tick());
    notifyListeners();
  }

  void stop() {
    engine.stop();
    if (_playing && !_holdBackground) unawaited(keeper.stop());
    _playing = false;
    _activeSong = null;
    _pendingSection = null;
    _poll?.cancel();
    _poll = null;
    _pos = const Position();
    _pushSong(); // put the live metronome back in the engine
    notifyListeners();
  }

  void _tick() {
    if (_playing && !engine.isRunning) {
      final done = _activeSong;
      if (done != null) onSongFinished?.call(done);
      stop(); // a song reached its end
      return;
    }
    final p = engine.position();
    // the jump has happened once the new section's count-in is audible
    if (_pendingSection != null && p.countIn && p.section == _pendingSection) {
      _pendingSection = null;
    }
    if (p != _pos) {
      _pos = p;
      notifyListeners();
    }
  }

  void _changed() {
    if (_activeSong == null) _pushSong(); // a playing song is left alone
    _persist();
    notifyListeners();
  }

  /// Sends [song]'s grooves to the engine: each distinct groove or fill becomes one engine
  /// pattern, and every section is pointed at its own. [include] false leaves the drums out
  /// (export without drums); [clickOn] false mutes the click in addition to the song's own setting.
  void _pushDrums(Song song, {bool include = true, bool clickOn = true}) {
    final ids = <String, int>{};
    int slot(String? id) {
      if (id == null) return -1;
      final existing = ids[id];
      if (existing != null) return existing;
      final g = grooves.byId(id);
      if (g == null || ids.length >= 500) return -1; // deleted groove: that section stays quiet
      final n = ids.length;
      ids[id] = n;
      engine.setPattern(n, g.stepsPerBeat, g.steps, g.toGrid());
      return n;
    }

    for (var i = 0; i < song.sections.length; i++) {
      final s = song.sections[i];
      engine.setSectionDrums(i, slot(s.groove), s.groove == null ? -1 : slot(s.fill));
    }
    final drumsOn = include && song.drums && ids.isNotEmpty;
    // never leave a song silent: with the drums off (or none to play) the click stays on
    final click = clickOn && (song.click || !drumsOn);
    engine.setDrums(enabled: drumsOn, clickOn: click);
  }

  void _pushSong() {
    engine.setDrums(enabled: false, clickOn: true); // the live metronome has no drums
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
    if (_playing) unawaited(keeper.stop());
    engine.stop();
    engine.dispose();
    super.dispose();
  }
}
