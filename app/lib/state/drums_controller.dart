import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../drums/groove.dart';
import '../songs/song.dart';
import 'metronome_controller.dart';

/// Where the drum jam (the Drums tab's own arrangement) is kept.
abstract class JamRepository {
  Future<Song?> load();
  Future<void> save(Song jam);
}

class MemoryJamRepository implements JamRepository {
  MemoryJamRepository([this.jam]);
  Song? jam;
  int saveCount = 0;

  @override
  Future<Song?> load() async => jam;

  @override
  Future<void> save(Song s) async {
    jam = s;
    saveCount++;
  }
}

/// `jam.json` next to the songs.
class FileJamRepository implements JamRepository {
  FileJamRepository({this.directory});
  final Directory? directory;

  Future<File> _file() async {
    final base = directory ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}metronome');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}jam.json');
  }

  @override
  Future<Song?> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return null;
      return Song.fromJson(jsonDecode(await file.readAsString()) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }

  @override
  Future<void> save(Song jam) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode(jam.toJson()));
    await tmp.rename(file.path);
  }
}

const jamId = 'jam';

/// The Drums tab: a quick drum arrangement to play along to. It is a song of sections, each
/// with its own groove and number of bars, played at the metronome's tempo and repeated until
/// you stop it. Changes to a groove are heard at once; changes to the arrangement (bars,
/// sections) take effect the next time you press Play.
class DrumsController extends ChangeNotifier {
  DrumsController(this.metronome, {this.repository, Song? initial})
      : _jam = initial ?? defaultJam() {
    metronome.addListener(notifyListeners); // the bar counter follows playback
  }

  final MetronomeController metronome;
  final JamRepository? repository;
  Song _jam;
  int _selected = 0;

  static Song defaultJam() => const Song(id: jamId, name: 'Drum jam', loop: true, sections: [
        SongSection(name: 'Verse', bars: 8, groove: 'rock-basic', fill: 'fill-snare'),
      ]);

  Song get jam => _jam;
  List<SongSection> get sections => _jam.sections;
  int get selected => _selected.clamp(0, _jam.sections.length - 1);
  SongSection get current => _jam.sections[selected];

  Future<void> restore() async {
    final s = await repository?.load();
    if (s != null && s.sections.isNotEmpty) {
      _jam = s.copyWith(sections: s.sections);
      _selected = 0;
      notifyListeners();
    }
  }

  /// The jam as a song the engine can play, at the metronome's current tempo.
  Song get playable => Song(
        id: jamId,
        name: _jam.name,
        loop: true,
        click: _jam.click,
        drums: true,
        sections: [for (final s in _jam.sections) s.copyWith(bpmStart: metronome.bpm.toDouble(), bpmEnd: metronome.bpm.toDouble())],
      );

  bool get playing => metronome.playing && metronome.activeSong?.id == jamId;

  /// 0-based bar and section being played, or null when not playing (or in the count-in).
  ({int section, int bar})? get playhead {
    if (!playing || metronome.position.countIn) return null;
    return (section: metronome.position.section, bar: metronome.position.bar);
  }

  void togglePlay() {
    if (playing) {
      metronome.stop();
    } else {
      metronome.playSong(playable, loop: true);
    }
  }

  void select(int i) {
    _selected = i.clamp(0, _jam.sections.length - 1);
    notifyListeners();
  }

  void _set(List<SongSection> sections, {Song? song}) {
    _jam = (song ?? _jam).copyWith(sections: sections);
    repository?.save(_jam);
    notifyListeners();
  }

  void _setCurrent(SongSection s) =>
      _set([for (var i = 0; i < sections.length; i++) i == selected ? s : sections[i]]);

  void setClick(bool on) {
    _jam = _jam.copyWith(click: on);
    repository?.save(_jam);
    notifyListeners();
  }

  void rename(String name) => _setCurrent(current.copyWith(name: name));
  void setBars(int bars) => _setCurrent(current.copyWith(bars: bars));

  /// Picking a groove also sets the section's time signature to the one the groove is written for.
  void setGroove(String? id) {
    final g = metronome.grooves.byId(id);
    _setCurrent(id == null
        ? current.copyWith(clearGroove: true, clearFill: true)
        : g == null
            ? current.copyWith(groove: id)
            : current.copyWith(groove: id, num: g.num, den: g.den));
  }

  void setFill(String? id) =>
      _setCurrent(id == null ? current.copyWith(clearFill: true) : current.copyWith(fill: id));

  /// Stores an edit of the selected section's groove. A built-in groove is never changed: the
  /// edit is saved as your own copy and the section switches to it. Heard at once while playing.
  void editGroove(Groove original, Groove edited) {
    final saved = metronome.grooves.saveEdit(original, edited);
    if (saved.id != current.groove || saved.num != current.num) setGroove(saved.id);
    metronome.refreshDrums();
    notifyListeners();
  }

  /// Adds a section after the selected one, a copy of it.
  void addSection() {
    final src = current;
    final copy = src.copyWith(name: src.name.isEmpty ? '' : src.name);
    final at = selected + 1;
    _set([...sections.take(at), copy, ...sections.skip(at)]);
    _selected = at;
    notifyListeners();
  }

  void removeSelected() {
    if (sections.length < 2) return;
    final at = selected;
    _set([...sections]..removeAt(at));
    _selected = at.clamp(0, sections.length - 1);
    notifyListeners();
  }

  @override
  void dispose() {
    metronome.removeListener(notifyListeners);
    super.dispose();
  }
}
