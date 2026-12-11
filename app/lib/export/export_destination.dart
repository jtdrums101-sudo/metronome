import 'dart:io';
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';

/// Where an exported file ends up. The app only knows this interface, so the
/// real save dialog can be swapped for a fake in tests.
abstract class ExportDestination {
  /// Asks the user where to save and writes [bytes] there. Returns the saved
  /// location, or null if the user cancelled.
  Future<String?> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String dialogTitle,
  });

  /// True where several files can be written straight into a folder the user picks (Windows).
  /// Elsewhere several songs are bundled into one zip instead.
  bool get savesToFolder => false;

  /// Asks the user for a folder and writes every file in [files] (name -> bytes) into it, never
  /// overwriting a file that is already there (a number is added instead). Returns the folder
  /// and the names actually written, or null if the user cancelled.
  Future<({String folder, List<String> names})?> saveFolder({
    required Map<String, Uint8List> files,
    required String dialogTitle,
  }) async =>
      null;
}

/// The system "Save as" dialog: a file dialog on Windows, the document picker on Android.
class FilePickerDestination implements ExportDestination {
  const FilePickerDestination();

  @override
  Future<String?> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String dialogTitle,
  }) async {
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: mimeType,
      dialogTitle: dialogTitle,
    );
    if (uri == null) return null;
    return uri.scheme == 'file' ? uri.toFilePath() : uri.toString();
  }

  @override
  bool get savesToFolder => Platform.isWindows;

  @override
  Future<({String folder, List<String> names})?> saveFolder({
    required Map<String, Uint8List> files,
    required String dialogTitle,
  }) async {
    final folder = await FilePicker.getDirectoryPath(dialogTitle: dialogTitle);
    if (folder == null) return null;
    final names = <String>[];
    for (final e in files.entries) {
      final name = freeName(e.key, (n) => File('$folder${Platform.pathSeparator}$n').existsSync());
      await File('$folder${Platform.pathSeparator}$name').writeAsBytes(e.value);
      names.add(name);
    }
    return (folder: folder, names: names);
  }
}

/// [name], or "name (2).ext", "name (3).ext"... the first one for which [taken] is false.
String freeName(String name, bool Function(String) taken) {
  if (!taken(name)) return name;
  final dot = name.lastIndexOf('.');
  final stem = dot > 0 ? name.substring(0, dot) : name;
  final ext = dot > 0 ? name.substring(dot) : '';
  for (var i = 2;; i++) {
    final candidate = '$stem ($i)$ext';
    if (!taken(candidate)) return candidate;
  }
}

/// Keeps "saved" files in memory (tests).
class MemoryDestination implements ExportDestination {
  final Map<String, Uint8List> saved = {};
  bool cancel = false;
  String? failWith;

  /// Pretend to be Windows: several songs are saved as separate files in a folder.
  bool folderMode = false;
  final Map<String, Uint8List> folderSaved = {};
  ({String fileName, String mimeType, String dialogTitle})? lastRequest;

  @override
  Future<String?> save({
    required String fileName,
    required Uint8List bytes,
    required String mimeType,
    required String dialogTitle,
  }) async {
    lastRequest = (fileName: fileName, mimeType: mimeType, dialogTitle: dialogTitle);
    if (failWith != null) throw Exception(failWith);
    if (cancel) return null;
    saved[fileName] = bytes;
    return '/saved/$fileName';
  }

  @override
  bool get savesToFolder => folderMode;

  @override
  Future<({String folder, List<String> names})?> saveFolder({
    required Map<String, Uint8List> files,
    required String dialogTitle,
  }) async {
    lastRequest = (fileName: '(folder)', mimeType: '', dialogTitle: dialogTitle);
    if (failWith != null) throw Exception(failWith);
    if (cancel) return null;
    folderSaved.addAll(files);
    return (folder: '/saved/folder', names: files.keys.toList());
  }
}
