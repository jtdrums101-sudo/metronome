import 'dart:io';
import 'dart:typed_data';

import 'package:path_provider/path_provider.dart';

import '../songs/song.dart';
import '../state/metronome_controller.dart';
import 'export_destination.dart';
import 'export_options.dart';
import 'midi_export.dart';

class ExportException implements Exception {
  ExportException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ExportResult {
  const ExportResult({
    required this.savedTo,
    required this.fileName,
    required this.bytes,
    required this.duration,
  });

  final String savedTo;
  final String fileName;
  final int bytes;
  final Duration duration;
}

/// Renders a song (audio via the engine, MIDI directly) and hands it to the
/// destination so the user can pick where it goes.
class SongExporter {
  SongExporter({
    required this.controller,
    required this.destination,
    Future<Directory> Function()? tempDir,
  }) : _tempDir = tempDir ?? getTemporaryDirectory;

  final MetronomeController controller;
  final ExportDestination destination;
  final Future<Directory> Function() _tempDir;

  /// Returns null if the user cancelled the save dialog.
  /// Throws [ExportException] for anything the user can fix or should know about.
  Future<ExportResult?> export(Song song, ExportOptions options, {String? fileStem}) async {
    if (song.sections.isEmpty) throw ExportException('Add at least one section first.');
    if (options.format.isAudio && !options.hasSound) {
      throw ExportException('Nothing to export: switch on the click, the voice count or the announcements.');
    }
    final fileName = '${sanitizeFileName(fileStem ?? song.name)}.${options.format.extension}';

    final Uint8List bytes;
    if (options.format == ExportFormat.midi) {
      bytes = buildMidiClickTrack(song);
    } else {
      final dir = await _tempDir();
      final temp = File('${dir.path}${Platform.pathSeparator}'
          'metronome_export_${DateTime.now().microsecondsSinceEpoch}.${options.format.extension}');
      try {
        controller.renderSong(song, options, temp.path);
        bytes = temp.readAsBytesSync(); // same thread as the render: nothing else is waiting
      } finally {
        if (temp.existsSync()) temp.deleteSync();
      }
    }

    final String? saved;
    try {
      saved = await destination.save(
        fileName: fileName,
        bytes: bytes,
        mimeType: options.format.mimeType,
        dialogTitle: 'Save ${options.format.label}',
      );
    } catch (e) {
      throw ExportException('Could not save the file: $e');
    }
    if (saved == null) return null;
    return ExportResult(
      savedTo: saved,
      fileName: fileName,
      bytes: bytes.length,
      duration: song.duration,
    );
  }
}
