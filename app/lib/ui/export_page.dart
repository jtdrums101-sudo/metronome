import 'package:flutter/material.dart';

import '../engine/models.dart' show EngineException;
import '../export/export_options.dart';
import '../export/song_exporter.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';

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

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final song = widget.song;
    final m = widget.metronome;
    final o = _options;
    final size = estimatedBytes(song, o);
    final isAudio = o.format.isAudio;

    return Scaffold(
      appBar: AppBar(title: const Text('Export')),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              Text(song.name.isEmpty ? 'Untitled' : song.name, style: t.textTheme.headlineSmall),
              const SizedBox(height: 2),
              Text('${song.summary} · ${formatDuration(song.duration)}',
                  style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 20),
              Text('Format', style: t.textTheme.titleMedium),
              const SizedBox(height: 8),
              for (final f in ExportFormat.values) ...[
                _FormatTile(
                  format: f,
                  selected: f == o.format,
                  onTap: () => _set(o.copyWith(format: f)),
                ),
                const SizedBox(height: 8),
              ],
              if (isAudio) ...[
                const SizedBox(height: 12),
                Text('Audio', style: t.textTheme.titleMedium),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 24,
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
                const SizedBox(height: 8),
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
                const SizedBox(height: 4),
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
              const SizedBox(height: 8),
              Text(
                size == null
                    ? 'Length ${formatDuration(song.duration)} · file size: small (typically about a tenth of WAV)'
                    : 'Length ${formatDuration(song.duration)} · about ${formatBytes(size)}',
                key: const Key('size-estimate'),
                style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
              ),
              if (size != null && size > 100 * 1024 * 1024)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    'That is a large file. FLAC or mono keeps it much smaller, and big files can '
                    'run out of memory on some phones.',
                    key: const Key('size-warning'),
                    style: t.textTheme.bodySmall?.copyWith(color: cs.error),
                  ),
                ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('export-button'),
                onPressed: _busy || (isAudio && !o.hasSound) ? null : _export,
                icon: _busy
                    ? const SizedBox(
                        width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.file_download_outlined),
                label: Text(_busy ? 'Exporting…' : 'Export'),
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

class _FormatTile extends StatelessWidget {
  const _FormatTile({required this.format, required this.selected, required this.onTap});
  final ExportFormat format;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    return Card(
      key: Key('format-${format.name}'),
      color: selected ? cs.primaryContainer.withValues(alpha: 0.35) : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(color: selected ? cs.primary : cs.outlineVariant, width: selected ? 1.5 : 1),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          child: Row(
            children: [
              Icon(selected ? Icons.radio_button_checked : Icons.radio_button_unchecked,
                  color: selected ? cs.primary : cs.outline),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(format.label, style: t.textTheme.titleSmall),
                    Text(format.description,
                        style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
