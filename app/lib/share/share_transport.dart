import 'dart:io' show Platform;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:share_plus/share_plus.dart';

/// A file the user picked to import.
class PickedFile {
  const PickedFile({required this.name, required this.bytes});
  final String name;
  final Uint8List bytes;
}

/// How share files get off and onto this device. The app only knows this interface,
/// so tests use a fake.
abstract class ShareTransport {
  /// Android: the system share sheet. Windows: a "Save as" dialog. Returns a short
  /// description of what happened, or null if the user backed out.
  Future<String?> send({required String fileName, required Uint8List bytes, required String title});

  /// Lets the user pick a file; null if they backed out.
  Future<PickedFile?> pick();
}

class SystemShareTransport implements ShareTransport {
  const SystemShareTransport();

  @override
  Future<String?> send({
    required String fileName,
    required Uint8List bytes,
    required String title,
  }) async {
    if (Platform.isAndroid || Platform.isIOS) {
      final r = await SharePlus.instance.share(ShareParams(
        title: title,
        subject: title,
        files: [XFile.fromData(bytes, name: fileName, mimeType: 'application/octet-stream')],
        fileNameOverrides: [fileName],
      ));
      return r.status == ShareResultStatus.dismissed ? null : 'Shared $fileName';
    }
    final uri = await FilePicker.saveFile(
      fileName: fileName,
      bytes: bytes,
      mimeType: 'application/octet-stream',
      dialogTitle: title,
    );
    if (uri == null) return null;
    return 'Saved ${uri.scheme == 'file' ? uri.toFilePath() : fileName}';
  }

  @override
  Future<PickedFile?> pick() async {
    // Any file type: Android's picker does not know ".metro", and sharing apps may
    // rename files. A file that is not ours is refused when it is read.
    final f = await FilePicker.pickFile(dialogTitle: 'Choose a MetronomeX file');
    if (f == null) return null;
    return PickedFile(name: f.name, bytes: await f.readAsBytes());
  }
}

/// Keeps shared files in memory (tests and the browser preview).
class MemoryShareTransport implements ShareTransport {
  final Map<String, Uint8List> sent = {};
  bool cancelSend = false;
  String? failWith;
  PickedFile? toPick;

  @override
  Future<String?> send({
    required String fileName,
    required Uint8List bytes,
    required String title,
  }) async {
    if (failWith != null) throw Exception(failWith);
    if (cancelSend) return null;
    sent[fileName] = bytes;
    return 'Shared $fileName';
  }

  @override
  Future<PickedFile?> pick() async => toPick;
}
