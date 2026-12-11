import 'package:flutter/material.dart';

import '../engine/models.dart' show AudioFileFormat, EngineException;
import '../export/export_options.dart';
import '../export/song_exporter.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import 'export_settings.dart';
import 'keyboard.dart';
import 'select_all_on_focus.dart';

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
    _options = m.exportPrefs.copyWith(
      includeClick: !m.clickMuted && widget.song.click,
      includeDrums: widget.song.hasDrums && widget.song.drums,
      includeVoice: m.voiceEnabled && m.voiceAvailable,
      includeCues: m.cuesEnabled && m.cuesAvailable && _songHasCues,
    );
    _name = TextEditingController(text: clickStem(widget.song.name));
  }

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _set(ExportOptions o) => setState(() {
        widget.metronome.setExportPrefs(o); // the format choices are remembered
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
    final sizeText = size == null
        ? (isAudio
            ? '${formatDuration(song.duration)} · about a tenth of WAV'
            : formatDuration(song.duration))
        : '${formatDuration(song.duration)} · about ${formatBytes(size)}';
    final detail = isAudio
        ? '${o.sampleRate == 44100 ? '44.1' : '48'} kHz · ${o.mono ? 'mono' : 'stereo'}'
        : 'tempo map and markers';

    return Scaffold(
      backgroundColor: Colors.transparent,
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
      body: centeredColumn(
        640,
        const EdgeInsets.fromLTRB(20, 4, 20, 24),
        (padding) => ListView(
            padding: padding,
            children: [
              Text(song.name.isEmpty ? 'Untitled' : song.name, style: t.textTheme.headlineSmall),
              const SizedBox(height: 2),
              Text(song.summary,
                  style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              const SizedBox(height: 20),
              ExportSettings(
                options: o,
                onChanged: _set,
                voiceAvailable: m.voiceAvailable,
                cuesAvailable: m.cuesAvailable,
                anySongHasCues: _songHasCues,
                anySongHasDrums: widget.song.hasDrums,
                cuesSubtitle: _songHasCues
                    ? '"chorus", "break", … before each section'
                    : 'No section in this song has a voice cue yet',
              ),
              const SizedBox(height: 20),
              SelectAllOnFocus(child: TextField(
                key: const Key('file-name'),
                controller: _name,
                onTapOutside: closeKeyboard,
                textInputAction: TextInputAction.done,
                onSubmitted: closeKeyboard,
                onChanged: (_) => setState(() {
                  _result = null;
                  _error = null;
                }),
                decoration: InputDecoration(
                  labelText: 'File name',
                  suffixText: '.${o.format.extension}',
                ),
              )),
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
          )),
    );
  }
}
