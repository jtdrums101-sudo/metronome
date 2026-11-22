/// What the user can choose when exporting a song.
library;

import '../engine/models.dart';
import '../songs/song.dart';

enum ExportFormat {
  wav16('WAV · 16-bit', 'wav', 'audio/wav',
      'Plays everywhere. The usual choice for click tracks.', AudioFileFormat.wav, 16),
  wav24('WAV · 24-bit', 'wav', 'audio/wav',
      'Studio quality for DAW sessions. 50% bigger than 16-bit.', AudioFileFormat.wav, 24),
  wav32f('WAV · 32-bit float', 'wav', 'audio/wav',
      'Maximum headroom for further editing. Twice the size of 16-bit.', AudioFileFormat.wav, 32),
  flac16('FLAC · 16-bit', 'flac', 'audio/flac',
      'Lossless like WAV, but typically 90% smaller. Great for phones.', AudioFileFormat.flac, 16),
  flac24('FLAC · 24-bit', 'flac', 'audio/flac',
      'Lossless 24-bit in a much smaller file.', AudioFileFormat.flac, 24),
  midi('MIDI click track', 'mid', 'audio/midi',
      'Tempo map, time signatures, section markers and click notes for Logic, Ableton, Cubase…',
      null, 0);

  const ExportFormat(this.label, this.extension, this.mimeType, this.description,
      this.audioFormat, this.bits);

  final String label;
  final String extension;
  final String mimeType;
  final String description;

  /// null for MIDI.
  final AudioFileFormat? audioFormat;
  final int bits;

  bool get isAudio => audioFormat != null;
}

class ExportOptions {
  const ExportOptions({
    this.format = ExportFormat.wav16,
    this.sampleRate = 48000,
    this.mono = false,
    this.includeClick = true,
    this.includeVoice = false,
    this.includeCues = false,
  });

  final ExportFormat format;
  final int sampleRate; // 44100 or 48000
  final bool mono;
  final bool includeClick;
  final bool includeVoice;
  final bool includeCues;

  ExportOptions copyWith({
    ExportFormat? format,
    int? sampleRate,
    bool? mono,
    bool? includeClick,
    bool? includeVoice,
    bool? includeCues,
  }) =>
      ExportOptions(
        format: format ?? this.format,
        sampleRate: sampleRate ?? this.sampleRate,
        mono: mono ?? this.mono,
        includeClick: includeClick ?? this.includeClick,
        includeVoice: includeVoice ?? this.includeVoice,
        includeCues: includeCues ?? this.includeCues,
      );

  /// Audio needs at least one of click, counting voice or section announcements.
  bool get hasSound => includeClick || includeVoice || includeCues;
}

/// Approximate size of the exported file, or null when it cannot be predicted well (FLAC).
int? estimatedBytes(Song song, ExportOptions o) {
  final seconds = song.duration.inMilliseconds / 1000;
  switch (o.format) {
    case ExportFormat.midi:
      return 200 + song.totalBars * 80;
    case ExportFormat.flac16:
    case ExportFormat.flac24:
      return null;
    case ExportFormat.wav16:
    case ExportFormat.wav24:
    case ExportFormat.wav32f:
      final bytes = o.format.bits ~/ 8;
      return (seconds * o.sampleRate * (o.mono ? 1 : 2) * bytes).round() + 44;
  }
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).round()} KB';
  final mb = bytes / (1024 * 1024);
  return mb < 100 ? '${mb.toStringAsFixed(1)} MB' : '${mb.round()} MB';
}

/// A safe file name stem: no path separators or characters Windows rejects.
String sanitizeFileName(String name, {String fallback = 'song'}) {
  var s = name.replaceAll(RegExp(r'[<>:"/\\|?*\x00-\x1F]'), '_').trim();
  s = s.replaceAll(RegExp(r'^[.\s]+|[.\s]+$'), '');
  if (s.isEmpty) return fallback;
  const reserved = {'con', 'prn', 'aux', 'nul', 'com1', 'com2', 'com3', 'lpt1', 'lpt2', 'lpt3'};
  if (reserved.contains(s.toLowerCase())) s = '_$s';
  return s.length > 100 ? s.substring(0, 100) : s;
}
