import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'builtin_grooves.dart';
import 'groove.dart';

/// Where the user's own grooves are kept.
abstract class GrooveRepository {
  Future<List<Groove>> load();
  Future<void> save(List<Groove> grooves);
}

class MemoryGrooveRepository implements GrooveRepository {
  MemoryGrooveRepository([List<Groove> initial = const []]) : _grooves = List.of(initial);
  List<Groove> _grooves;
  int saveCount = 0;

  @override
  Future<List<Groove>> load() async => List.of(_grooves);

  @override
  Future<void> save(List<Groove> grooves) async {
    _grooves = List.of(grooves);
    saveCount++;
  }
}

/// `grooves.json` next to the songs.
class FileGrooveRepository implements GrooveRepository {
  FileGrooveRepository({this.directory});
  final Directory? directory;

  Future<File> _file() async {
    final base = directory ?? await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}${Platform.pathSeparator}metronome');
    if (!await dir.exists()) await dir.create(recursive: true);
    return File('${dir.path}${Platform.pathSeparator}grooves.json');
  }

  @override
  Future<List<Groove>> load() async {
    try {
      final file = await _file();
      if (!await file.exists()) return [];
      final data = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final out = <Groove>[];
      for (final raw in (data['grooves'] as List? ?? const [])) {
        try {
          out.add(Groove.fromJson(raw as Map<String, dynamic>));
        } catch (_) {} // skip one damaged groove, keep the rest
      }
      return out;
    } catch (_) {
      return [];
    }
  }

  @override
  Future<void> save(List<Groove> grooves) async {
    final file = await _file();
    final tmp = File('${file.path}.tmp');
    await tmp.writeAsString(jsonEncode({
      'version': 1,
      'grooves': [for (final g in grooves) g.toJson()],
    }));
    await tmp.rename(file.path);
  }
}

/// The built-in grooves plus the user's own, in one list. Built-ins never change: editing one
/// saves a copy ("Rock - basic (mine)"), see [editableCopy].
class GrooveLibrary extends ChangeNotifier {
  GrooveLibrary({this.repository, List<Groove> user = const []}) : _user = List.of(user);

  final GrooveRepository? repository;
  final List<Groove> _user;

  Future<void> restore() async {
    final repo = repository;
    if (repo == null) return;
    _user
      ..clear()
      ..addAll((await repo.load()).where((g) => !g.builtIn));
    notifyListeners();
  }

  List<Groove> get userGrooves => List.unmodifiable(_user);
  List<Groove> get all => [..._user, ...builtInGrooves];

  /// Grooves and fills separately, for pickers (the user's own first).
  List<Groove> get grooves => [for (final g in all) if (!g.isFill) g];
  List<Groove> get fills => [for (final g in all) if (g.isFill) g];

  Groove? byId(String? id) {
    if (id == null) return null;
    for (final g in _user) {
      if (g.id == id) return g;
    }
    for (final g in builtInGrooves) {
      if (g.id == id) return g;
    }
    return null;
  }

  int _counter = 0;
  String newId() => 'u-${DateTime.now().microsecondsSinceEpoch}-${_counter++}';

  /// A copy of [g] that can be edited: [g] itself when it is already the user's own,
  /// otherwise a new user groove named "NAME (mine)".
  Groove editableCopy(Groove g) {
    if (!g.builtIn) return g;
    final copy = g.copyWith(id: newId(), name: '${g.name} (mine)', builtIn: false);
    _user.insert(0, copy);
    _save();
    notifyListeners();
    return copy;
  }

  /// Stores an edit of [original]. A built-in is never changed: its edit is saved as the user's
  /// own copy ("<name> (mine)"). Returns the groove that now holds the edit.
  Groove saveEdit(Groove original, Groove edited) {
    var result = edited;
    if (original.builtIn) {
      final copy = editableCopy(original);
      result = edited.copyWith(id: copy.id, name: copy.name, builtIn: false);
    }
    update(result);
    return result;
  }

  /// A new empty groove of the given shape.
  Groove createBlank({String name = 'New groove', int stepsPerBeat = 4, int steps = 16, int num = 4, int den = 4, bool isFill = false}) {
    final g = Groove(id: newId(), name: name, stepsPerBeat: stepsPerBeat, steps: steps, hits: const {}, num: num, den: den, isFill: isFill);
    _user.insert(0, g);
    _save();
    notifyListeners();
    return g;
  }

  Groove duplicate(Groove g) {
    final copy = g.copyWith(id: newId(), name: '${g.name} copy', builtIn: false);
    _user.insert(0, copy);
    _save();
    notifyListeners();
    return copy;
  }

  /// Saves an edited user groove (built-ins are ignored).
  void update(Groove g) {
    if (g.builtIn) return;
    final i = _user.indexWhere((x) => x.id == g.id);
    if (i < 0) {
      _user.insert(0, g);
    } else {
      _user[i] = g;
    }
    _save();
    notifyListeners();
  }

  void delete(String id) {
    _user.removeWhere((g) => g.id == id);
    _save();
    notifyListeners();
  }

  void _save() {
    final repo = repository;
    if (repo != null) repo.save(_user);
  }
}
