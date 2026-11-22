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
}

/// Keeps "saved" files in memory (tests).
class MemoryDestination implements ExportDestination {
  final Map<String, Uint8List> saved = {};
  bool cancel = false;
  String? failWith;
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
}
