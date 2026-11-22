import 'package:flutter/material.dart';

import '../engine/models.dart' show AudioFileFormat, EngineException;
import '../export/export_options.dart';
import '../export/song_exporter.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../theme/app_theme.dart';

/// Export a song as an audio file (WAV / FLAC) or a MIDI click track.
class ExportPage extends StatefulWidget {
  const ExportPage({
    super.key,
    required this.song,
    required this.metronome,
    required this.exporter,
  });

  final Song song;
  final MetronomeController metronome;
  final SongExporter exporter;

  @override
  State<ExportPage> createState() => _ExportPageState();
}

class _ExportPageState extends State<ExportPage> {
  late ExportOptions _options;
  late final TextEditingController _name;
  bool _busy = false;
  String? _error;
  ExportResult? _result;

  bool get _songHasCues => widget.song.sections.any((s) => s.cue != null);

  @override
  void initState() {
    super.initState();
    final m = widget.metronome;
    _options = ExportOptions(
      includeClick: !m.clickMuted,
      includeVoice: m.voiceEnabled && m.voiceAvailable,
      includeCues: m.cuesEnabled && m.cuesAvailable && _songHasCues,
    );
    _name = TextEditingController(text: sanitizeFileName(widget.song.name));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(ExportOptions o) => setState(() {
        _options = o;
        _result = null;
        _error = null;
      });

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _error = null;
      _result = null;
    });
    // let the progress indicator paint before the (synchronous) render starts
    await Future<void>.delayed(const Duration(milliseconds: 60));
    try {
      final r = await widget.exporter.export(widget.song, _options, fileStem: _name.text);
      if (!mounted) return;
      setState(() => _result = r);
    } on ExportException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on EngineException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      if (mounted) setState(() => _error = 'Export failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// WAV / FLAC / MIDI: the file family. The bit depth is chosen separately.
  static String _family(ExportFormat f) => switch (f.audioFormat) {
        AudioFileFormat.wav => 'WAV',
        AudioFileFormat.flac => 'FLAC',
        null => 'MIDI',
      };

  static String _bitsLabel(ExportFormat f) => f.bits == 32 ? '32-bit float' : '${f.bits}-bit';

  void _pickFamily(String family) {
    final inFamily = [for (final f in ExportFormat.values) if (_family(f) == family) f];
    // keep the same bit depth when the new family offers it
    final same = inFamily.where((f) => f.bits == _options.format.bits);
    _set(_options.copyWith(format: same.isNotEmpty ? same.first : inFamily.first));
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final song = widget.song;
    final m = widget.metronome;
    final o = _options;
    final size = estimatedBytes(song, o);
    final isAudio = o.format.isAudio;
    final family = _family(o.format);
    final bitChoices = [for (final f in ExportFormat.values) if (_family(f) == family && f.isAudio) f];
    final sizeText = size == null
        ? (isAudio
            ? '${formatDuration(song.duration)} · about a tenth of WAV'
            : formatDuration(song.duration))
        : '${formatDuration(song.duration)} · about ${formatBytes(size)}';
    final detail = isAudio
        ? '${o.sampleRate == 44100 ? '44.1' : '48'} kHz · ${o.mono ? 'mono' : 'stereo'}'
        : 'tempo map and markers';

    return Scaffold(
      appBar: AppBar(title: const Text('Export')),
      bottomNavigationBar: Material(
        color: cs.surfaceContainerLowest,
        child: SafeArea(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(sizeText, key: const Key('size-estimate'), style: t.textTheme.titleSmall),
                          Text(detail,
                              style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                        ],
                      ),
                    ),
                    const SizedBox(width: 16),
                    FilledButton.icon(
                      key: const Key('export-button'),
                      onPressed: _busy || (isAudio && !o.hasSound) ? null : _export,
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Palette.onRed))
                          : const Icon(Icons.file_download_outlined),
                      label: Text(_busy ? 'Exporting…' : 'Export'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
            children: [
              Text(song.name.isEmpty ? 'Untitled' : song.name, style: t.textTheme.headlineSmall),
              const SizedBox(height: 2),
              Text(song.summary,
                  style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: SegmentedButton<String>(
                  key: const Key('format-family'),
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 'WAV', label: Text('WAV')),
                    ButtonSegment(value: 'FLAC', label: Text('FLAC')),
                    ButtonSegment(value: 'MIDI', label: Text('MIDI')),
                  ],
                  selected: {family},
                  onSelectionChanged: (s) => _pickFamily(s.first),
                ),
              ),
              if (isAudio) ...[
                const SizedBox(height: 14),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final f in bitChoices)
                      ChoiceChip(
                        key: Key('format-${f.name}'),
                        label: Text(_bitsLabel(f)),
                        selected: f == o.format,
                        onSelected: (_) => _set(o.copyWith(format: f)),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              Text(o.format.description,
                  key: const Key('format-hint'),
                  style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
              if (isAudio) ...[
                const SizedBox(height: 20),
                Wrap(
                  spacing: 16,
                  runSpacing: 12,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    SegmentedButton<int>(
                      key: const Key('rate'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 44100, label: Text('44.1 kHz')),
                        ButtonSegment(value: 48000, label: Text('48 kHz')),
                      ],
                      selected: {o.sampleRate},
                      onSelectionChanged: (s) => _set(o.copyWith(sampleRate: s.first)),
                    ),
                    SegmentedButton<bool>(
                      key: const Key('channels'),
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: false, label: Text('Stereo')),
                        ButtonSegment(value: true, label: Text('Mono')),
                      ],
                      selected: {o.mono},
                      onSelectionChanged: (s) => _set(o.copyWith(mono: s.first)),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Text('Include', style: t.textTheme.labelLarge?.copyWith(color: cs.onSurfaceVariant)),
                SwitchListTile(
                  key: const Key('inc-click'),
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Click'),
                  value: o.includeClick,
                  onChanged: (v) => _set(o.copyWith(includeClick: v)),
                ),
                if (m.voiceAvailable)
                  SwitchListTile(
                    key: const Key('inc-voice'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Voice count'),
                    subtitle: const Text('"one, two, three, four…"'),
                    value: o.includeVoice,
                    onChanged: (v) => _set(o.copyWith(includeVoice: v)),
                  ),
                if (m.cuesAvailable)
                  SwitchListTile(
                    key: const Key('inc-cues'),
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Section announcements'),
                    subtitle: Text(_songHasCues
                        ? '"chorus", "break", … before each section'
                        : 'No section in this song has a voice cue yet'),
                    value: o.includeCues && _songHasCues,
                    onChanged: _songHasCues ? (v) => _set(o.copyWith(includeCues: v)) : null,
                  ),
                if (!o.hasSound)
                  Padding(
                    padding: const EdgeInsets.only(top: 4),
                    child: Text('Switch on at least one of these to export audio.',
                        style: t.textTheme.bodySmall?.copyWith(color: cs.error)),
                  ),
              ] else ...[
                const SizedBox(height: 12),
                Text(
                  'A MIDI file holds notes, not sound: your DAW needs an instrument on the '
                  'track to play them (a drum sampler, or a General MIDI synth). The click '
                  'notes are on MIDI channel 10: 76 accent, 77 beat, 75 subdivision, 56 count-in. '
                  'Each section becomes a marker, and gradual tempo changes are written into '
                  'the tempo map. For a ready-made sound, export WAV or FLAC instead.',
                  key: const Key('midi-note'),
                  style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                ),
              ],
              const SizedBox(height: 20),
              TextField(
                key: const Key('file-name'),
                controller: _name,
                onChanged: (_) => setState(() {
                  _result = null;
                  _error = null;
                }),
                decoration: InputDecoration(
                  labelText: 'File name',
                  suffixText: '.${o.format.extension}',
                ),
              ),
              if (size != null && size > 100 * 1024 * 1024)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Text(
                    'That is a large file. FLAC or mono keeps it much smaller, and big files can '
                    'run out of memory on some phones.',
                    key: const Key('size-warning'),
                    style: t.textTheme.bodySmall?.copyWith(color: cs.error),
                  ),
                ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Card(
                  key: const Key('export-error'),
                  color: cs.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(Icons.error_outline, color: cs.onErrorContainer),
                        const SizedBox(width: 12),
                        Expanded(
                            child: Text(_error!, style: TextStyle(color: cs.onErrorContainer))),
                      ],
                    ),
                  ),
                ),
              ],
              if (_result != null) ...[
                const SizedBox(height: 16),
                Card(
                  key: const Key('export-done'),
                  child: Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        Icon(Icons.check_circle_outline, color: cs.primary),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text('Saved ${_result!.fileName} (${formatBytes(_result!.bytes)})',
                                  style: t.textTheme.titleSmall),
                              const SizedBox(height: 2),
                              SelectableText(_result!.savedTo,
                                  style: t.textTheme.bodySmall
                                      ?.copyWith(color: cs.onSurfaceVariant)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
