import 'dart:async';

import 'package:flutter/foundation.dart';

import '../playlists/playlist.dart';
import '../songs/song.dart';
import 'metronome_controller.dart';
import 'playlists_controller.dart';
import 'songs_controller.dart';

enum RunPhase {
  /// Nothing is running.
  idle,

  /// A song of the setlist is playing.
  playing,

  /// A song ended; counting down the pause before the next one starts by itself.
  pausing,

  /// A song ended; waiting for "Next" (auto-advance is off).
  waiting,

  /// The last song has ended.
  finished,
}

/// Plays a playlist: song after song, with the chosen pause between them.
/// Each song is played once (its own Repeat setting is ignored in a setlist).
class PlaylistRunner extends ChangeNotifier {
  PlaylistRunner({
    required this.controller,
    required this.songs,
    required this.playlists,
    this.secondUnit = const Duration(seconds: 1),
  }) {
    controller.addListener(_onController);
    controller.onSongFinished = _onSongFinished;
    playlists.addListener(_onPlaylists);
  }

  final MetronomeController controller;
  final SongsController songs;
  final PlaylistsController playlists;

  /// Length of one "second" of pause; shortened in tests.
  final Duration secondUnit;

  String? _playlistId;
  List<String> _ids = [];
  int _index = 0;
  RunPhase _phase = RunPhase.idle;
  int _countdown = 0;
  String? _expectedSongId;
  bool _advancing = false;
  Timer? _timer;

  RunPhase get phase => _phase;
  bool get running =>
      _phase == RunPhase.playing || _phase == RunPhase.pausing || _phase == RunPhase.waiting;
  String? get playlistId => _playlistId;
  int get index => _index;
  int get count => _ids.length;

  /// Seconds left of the pause (only while [phase] is [RunPhase.pausing]).
  int get countdown => _countdown;

  bool isRunning(String playlistId) => running && _playlistId == playlistId;

  Song? get currentSong => _songAt(_index);
  Song? get nextSong => _songAt(_index + 1);

  Song? _songAt(int i) => (i >= 0 && i < _ids.length) ? songs.byId(_ids[i]) : null;

  /// Starts [p] from its [from]-th entry.
  void start(Playlist p, {int from = 0}) {
    _timer?.cancel();
    _playlistId = p.id;
    _ids = [];
    var start = 0;
    for (var i = 0; i < p.songIds.length; i++) {
      final s = songs.byId(p.songIds[i]);
      if (s != null && s.sections.isNotEmpty) {
        if (i < from) start++;
        _ids.add(p.songIds[i]);
      }
    }
    if (_ids.isEmpty) {
      _phase = RunPhase.idle;
      notifyListeners();
      return;
    }
    controller.holdBackground(true);
    _playAt(start);
  }

  void _playAt(int i) {
    _timer?.cancel();
    if (i >= _ids.length) {
      _finish();
      return;
    }
    final song = songs.byId(_ids[i < 0 ? 0 : i]);
    if (song == null || song.sections.isEmpty) {
      _playAt(i + 1); // a song that was deleted or emptied meanwhile is skipped
      return;
    }
    _index = i < 0 ? 0 : i;
    _advancing = false;
    _phase = RunPhase.playing;
    _expectedSongId = song.id;
    controller.playSong(song, loop: false);
    notifyListeners();
  }

  /// Skips to the next song (also while waiting or pausing).
  void next() {
    if (!running) return;
    _playAt(_index + 1);
  }

  /// Goes back one song (or restarts the first).
  void previous() {
    if (!running) return;
    _playAt(_index > 0 ? _index - 1 : 0);
  }

  void stop() => _end(stopController: true);

  void _end({required bool stopController}) {
    _timer?.cancel();
    final wasRunning = running;
    _phase = RunPhase.idle;
    if (stopController && controller.playing) controller.stop();
    controller.holdBackground(false);
    if (wasRunning) notifyListeners();
  }

  void _finish() {
    _timer?.cancel();
    _phase = RunPhase.finished;
    if (controller.playing && controller.activeSong?.id == _expectedSongId) controller.stop();
    controller.holdBackground(false);
    notifyListeners();
  }

  // ---- reacting to the metronome and the data

  void _onSongFinished(Song song) {
    if (_phase != RunPhase.playing || song.id != _expectedSongId) return;
    // The controller stops itself right after this call; ignore that one notification.
    _advancing = true;
    scheduleMicrotask(() => _advancing = false);

    if (_index >= _ids.length - 1) {
      _phase = RunPhase.finished;
      notifyListeners();
      Timer.run(() => controller.holdBackground(false));
      return;
    }
    final p = playlists.byId(_playlistId ?? '');
    final auto = p?.autoAdvance ?? true;
    final pause = p?.pauseSeconds ?? 0;
    if (!auto) {
      _phase = RunPhase.waiting;
      notifyListeners();
      return;
    }
    _phase = RunPhase.pausing;
    _countdown = pause;
    notifyListeners();
    if (pause == 0) {
      _timer = Timer(Duration.zero, () => _playAt(_index + 1));
    } else {
      _timer = Timer.periodic(secondUnit, (t) {
        _countdown--;
        if (_countdown <= 0) {
          t.cancel();
          _playAt(_index + 1);
        } else {
          notifyListeners();
        }
      });
    }
  }

  void _onController() {
    if (!running || _advancing) return;
    if (_phase == RunPhase.playing) {
      final active = controller.activeSong;
      // stopped by the user, or something else was started
      if (!controller.playing || active?.id != _expectedSongId) {
        _end(stopController: false);
      }
    } else if (controller.playing) {
      _end(stopController: false); // the user started something while we were waiting
    }
  }

  void _onPlaylists() {
    final id = _playlistId;
    if (id != null && running && playlists.byId(id) == null) stop();
  }

  @override
  void dispose() {
    _timer?.cancel();
    controller.removeListener(_onController);
    if (controller.onSongFinished == _onSongFinished) controller.onSongFinished = null;
    playlists.removeListener(_onPlaylists);
    super.dispose();
  }
}
