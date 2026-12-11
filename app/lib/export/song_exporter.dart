import 'dart:io';
import 'dart:typed_data';

import 'package:archive/archive.dart';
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

/// What exporting several songs produced.
class BatchExportResult {
  const BatchExportResult({
    required this.savedTo,
    required this.fileName,
    required this.bytes,
    required this.count,
    required this.fileNames,
    this.skipped = const [],
    this.asFolder = false,
  });

  final String savedTo;

  /// The file that was saved: a .zip, or the song's own file when only one was exported.
  final String fileName;
  final int bytes;
  final int count;

  /// The names of the files inside, one per song.
  final List<String> fileNames;

  /// Songs left out because they have no sections.
  final List<String> skipped;

  /// The songs were saved as separate files in the folder [savedTo] (Windows), not as a zip.
  final bool asFolder;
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
    final bytes = await _render(song, options);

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

  Future<Uint8List> _render(Song song, ExportOptions options) async {
    if (options.format == ExportFormat.midi) return buildMidiClickTrack(song);
    final dir = await _tempDir();
    final temp = File('${dir.path}${Platform.pathSeparator}'
        'metronome_export_${DateTime.now().microsecondsSinceEpoch}.${options.format.extension}');
    try {
      controller.renderSong(song, options, temp.path);
      return temp.readAsBytesSync(); // same thread as the render: nothing else is waiting
    } finally {
      if (temp.existsSync()) temp.deleteSync();
    }
  }

  /// Exports several songs with the same [options]. One song is saved as an ordinary file;
  /// several are saved together in one .zip, each file named after its song.
  ///
  /// [onProgress] is told before each song starts; return true from [cancelled] to stop
  /// between songs (nothing is saved then). Returns null if cancelled or if the user
  /// backed out of the save dialog. Throws [ExportException] for what the user can fix.
  Future<BatchExportResult?> exportMany(
    List<Song> songs,
    ExportOptions options, {
    void Function(int done, int total, String songName)? onProgress,
    bool Function()? cancelled,
    String zipName = 'MetronomeX songs',
  }) async {
    final usable = [for (final s in songs) if (s.sections.isNotEmpty) s];
    final skipped = [for (final s in songs) if (s.sections.isEmpty) s.name.isEmpty ? 'Untitled' : s.name];
    if (usable.isEmpty) throw ExportException('Choose at least one song that has sections.');
    if (options.format.isAudio && !options.hasSound) {
      throw ExportException('Nothing to export: switch on the click, the voice count or the announcements.');
    }
    if (estimatedBatchBytes(usable, options) > maxBatchBytes) {
      throw ExportException(
          'That is too much for one file (about ${formatBytes(estimatedBatchBytes(usable, options))}). '
          'Choose FLAC or mono, or export fewer songs at a time.');
    }

    if (usable.length == 1) {
      final r = await export(usable.single, options);
      if (r == null) return null;
      return BatchExportResult(
        savedTo: r.savedTo,
        fileName: r.fileName,
        bytes: r.bytes,
        count: 1,
        fileNames: [r.fileName],
        skipped: skipped,
      );
    }

    final stems = uniqueStems([for (final s in usable) sanitizeFileName(s.name, fallback: 'Untitled')]);
    final folderMode = destination.savesToFolder;
    final archive = Archive();
    final files = <String, Uint8List>{};
    final names = <String>[];
    for (var i = 0; i < usable.length; i++) {
      onProgress?.call(i, usable.length, usable[i].name);
      // let the screen show the progress before the (synchronous) render starts
      await Future<void>.delayed(const Duration(milliseconds: 30));
      if (cancelled?.call() ?? false) return null;
      final Uint8List bytes;
      try {
        bytes = await _render(usable[i], options);
      } on ExportException {
        rethrow;
      } catch (e) {
        throw ExportException('Could not render "${usable[i].name}": $e');
      }
      final entry = '${stems[i]}.${options.format.extension}';
      if (folderMode) {
        files[entry] = bytes;
      } else {
        archive.addFile(ArchiveFile.noCompress(entry, bytes.length, bytes)); // audio does not shrink
      }
      names.add(entry);
    }
    onProgress?.call(usable.length, usable.length, '');
    if (folderMode) {
      // Windows: separate files in a folder, no zip
      final ({String folder, List<String> names})? saved;
      try {
        saved = await destination.saveFolder(files: files, dialogTitle: 'Choose a folder for ${usable.length} songs');
      } catch (e) {
        throw ExportException('Could not save the files: $e');
      }
      if (saved == null) return null;
      return BatchExportResult(
        savedTo: saved.folder,
        fileName: saved.names.first,
        bytes: files.values.fold<int>(0, (a, b) => a + b.length),
        count: usable.length,
        fileNames: saved.names,
        skipped: skipped,
        asFolder: true,
      );
    }
    final zip = ZipEncoder().encodeBytes(archive);
    final fileName = '${sanitizeFileName(zipName, fallback: 'songs')}.zip';
    final String? saved;
    try {
      saved = await destination.save(
        fileName: fileName,
        bytes: zip,
        mimeType: 'application/zip',
        dialogTitle: 'Save ${usable.length} songs',
      );
    } catch (e) {
      throw ExportException('Could not save the file: $e');
    }
    if (saved == null) return null;
    return BatchExportResult(
      savedTo: saved,
      fileName: fileName,
      bytes: zip.length,
      count: usable.length,
      fileNames: names,
      skipped: skipped,
    );
  }
}
