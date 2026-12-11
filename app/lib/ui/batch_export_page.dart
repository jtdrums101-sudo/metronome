import 'package:flutter/material.dart';

import '../engine/models.dart' show EngineException;
import '../export/export_options.dart';
import '../export/song_exporter.dart';
import '../songs/song.dart';
import '../state/metronome_controller.dart';
import '../state/songs_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import 'export_settings.dart';

/// Export several songs in one go: choose the songs, choose the settings once, and every
/// song is rendered with them and named after itself. Several songs are saved together in
/// one .zip file (one save dialog), or on Windows as separate files in a folder; a single song is saved as an ordinary file.
class BatchExportPage extends StatefulWidget {
  const BatchExportPage({
    super.key,
    required this.songs,
    required this.metronome,
    required this.exporter,
  });

  final SongsController songs;
  final MetronomeController metronome;
  final SongExporter exporter;

  @override
  State<BatchExportPage> createState() => _BatchExportPageState();
}

class _BatchExportPageState extends State<BatchExportPage> {
  late ExportOptions _options;
  late final Set<String> _selected;
  bool _busy = false;
  bool _cancel = false;
  int _done = 0;
  int _total = 0;
  String _current = '';
  String? _error;
  BatchExportResult? _result;

  List<Song> get _all => widget.songs.songs;
  List<Song> get _chosen => [for (final s in _all) if (_selected.contains(s.id) && s.sections.isNotEmpty) s];
  bool get _anyCues => _chosen.any((s) => s.sections.any((x) => x.cue != null));

  @override
  void initState() {
    super.initState();
    _selected = {for (final s in _all) if (s.sections.isNotEmpty) s.id};
    final m = widget.metronome;
    _options = m.exportPrefs.copyWith(
      includeClick: !m.clickMuted,
      includeDrums: _all.any((s) => s.hasDrums && s.drums),
      includeVoice: m.voiceEnabled && m.voiceAvailable,
      includeCues: m.cuesEnabled && m.cuesAvailable,
    );
  }

  void _setOptions(ExportOptions o) => setState(() {
        widget.metronome.setExportPrefs(o); // the format choices are remembered
        _options = o;
        _result = null;
        _error = null;
      });

  void _toggle(Song s, bool on) => setState(() {
        on ? _selected.add(s.id) : _selected.remove(s.id);
        _result = null;
        _error = null;
      });

  Future<void> _export() async {
    setState(() {
      _busy = true;
      _cancel = false;
      _error = null;
      _result = null;
      _done = 0;
      _total = _chosen.length;
      _current = '';
    });
    try {
      final r = await widget.exporter.exportMany(
        _chosen,
        _options,
        onProgress: (done, total, name) {
          if (mounted) {
            setState(() {
              _done = done;
              _total = total;
              _current = name;
            });
          }
        },
        cancelled: () => _cancel,
      );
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
    final m = widget.metronome;
    final o = _options;
    final chosen = _chosen;
    final selectable = [for (final s in _all) if (s.sections.isNotEmpty) s];
    final allOn = selectable.isNotEmpty && chosen.length == selectable.length;
    final total = estimatedBatchBytes(chosen, o);
    final tooBig = total > maxBatchBytes;
    final canExport = !_busy && chosen.isNotEmpty && !(o.format.isAudio && !o.hasSound) && !tooBig;
    final summary = chosen.isEmpty
        ? 'No songs chosen'
        : '${chosen.length} ${chosen.length == 1 ? 'song' : 'songs'} · about ${formatBytes(total)}';

    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(title: const Text('Export songs')),
      bottomNavigationBar: Material(
        color: cs.surfaceContainerLowest,
        child: SafeArea(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: _busy
                    ? Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            _current.isEmpty
                                ? 'Saving…'
                                : 'Exporting ${_done + 1} of $_total: $_current',
                            key: const Key('batch-progress-text'),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: t.textTheme.titleSmall,
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Expanded(
                                child: LinearProgressIndicator(
                                  key: const Key('batch-progress'),
                                  value: _total == 0 ? null : _done / _total,
                                  minHeight: 6,
                                ),
                              ),
                              const SizedBox(width: 12),
                              TextButton(
                                key: const Key('batch-cancel'),
                                onPressed: () => setState(() => _cancel = true),
                                child: const Text('Cancel'),
                              ),
                            ],
                          ),
                        ],
                      )
                    : Row(
                        children: [
                          Expanded(
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(summary, key: const Key('batch-summary'), style: t.textTheme.titleSmall),
                                Text(
                                  chosen.length > 1
                                      ? (widget.exporter.destination.savesToFolder
                                          ? 'saved as separate files in a folder you choose'
                                          : 'saved together as one .zip')
                                      : 'saved as one file',
                                  style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 16),
                          FilledButton.icon(
                            key: const Key('batch-export-button'),
                            onPressed: canExport ? _export : null,
                            icon: const Icon(Icons.file_download_outlined),
                            label: const Text('Export'),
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
            Row(
              children: [
                Expanded(
                  child: Text('Songs', style: t.textTheme.titleLarge),
                ),
                TextButton(
                  key: const Key('batch-select-all'),
                  onPressed: _busy || selectable.isEmpty
                      ? null
                      : () => setState(() {
                            if (allOn) {
                              _selected.clear();
                            } else {
                              _selected.addAll(selectable.map((s) => s.id));
                            }
                            _result = null;
                            _error = null;
                          }),
                  child: Text(allOn ? 'Select none' : 'Select all'),
                ),
              ],
            ),
            if (_all.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text('You have no songs yet.',
                    style: t.textTheme.bodyMedium?.copyWith(color: cs.onSurfaceVariant)),
              )
            else
              Card(
                child: Column(
                  children: [
                    for (var i = 0; i < _all.length; i++) ...[
                      if (i > 0) Divider(height: 1, color: cs.outlineVariant),
                      _songTile(context, _all[i]),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 24),
            Text('Settings for every song', style: t.textTheme.titleLarge),
            const SizedBox(height: 12),
            ExportSettings(
              options: o,
              onChanged: _busy ? (_) {} : _setOptions,
              voiceAvailable: m.voiceAvailable,
              cuesAvailable: m.cuesAvailable,
              anySongHasCues: _anyCues,
              anySongHasDrums: _chosen.any((s) => s.hasDrums),
              cuesSubtitle: _anyCues
                  ? '"chorus", "break", … before each section that has one'
                  : 'None of the chosen songs has a voice cue yet',
            ),
            const SizedBox(height: 16),
            Text(
              widget.exporter.destination.savesToFolder
                  ? 'Each file is named after its song. Several songs are saved as separate files in a folder you choose.'
                  : 'Each file is named after its song. Several songs are saved together in one .zip file.',
              key: const Key('batch-naming-note'),
              style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant),
            ),
            if (tooBig)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'That is too much for one file. Choose FLAC or mono, or export fewer songs at a time.',
                  key: const Key('batch-too-big'),
                  style: t.textTheme.bodySmall?.copyWith(color: cs.error),
                ),
              )
            else if (total > 150 * 1024 * 1024)
              Padding(
                padding: const EdgeInsets.only(top: 10),
                child: Text(
                  'That is a lot of data. FLAC or mono keeps it much smaller, and big files can '
                  'run out of memory on some phones.',
                  key: const Key('batch-size-warning'),
                  style: t.textTheme.bodySmall?.copyWith(color: cs.error),
                ),
              ),
            if (_error != null) ...[
              const SizedBox(height: 16),
              Card(
                key: const Key('batch-error'),
                color: cs.errorContainer,
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    children: [
                      Icon(Icons.error_outline, color: cs.onErrorContainer),
                      const SizedBox(width: 12),
                      Expanded(child: Text(_error!, style: TextStyle(color: cs.onErrorContainer))),
                    ],
                  ),
                ),
              ),
            ],
            if (_result != null) ...[
              const SizedBox(height: 16),
              Card(
                key: const Key('batch-done'),
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check_circle_outline, color: cs.primary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              _result!.count == 1
                                  ? 'Saved ${_result!.fileName} (${formatBytes(_result!.bytes)})'
                                  : _result!.asFolder
                                      ? 'Saved ${_result!.count} songs as separate files (${formatBytes(_result!.bytes)})'
                                      : 'Saved ${_result!.count} songs in ${_result!.fileName} (${formatBytes(_result!.bytes)})',
                              style: t.textTheme.titleSmall,
                            ),
                            const SizedBox(height: 2),
                            SelectableText(_result!.savedTo,
                                style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                            if (_result!.skipped.isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Text('Left out (no sections): ${_result!.skipped.join(', ')}',
                                  style: t.textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                            ],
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
    );
  }

  Widget _songTile(BuildContext context, Song s) {
    final t = Theme.of(context);
    final empty = s.sections.isEmpty;
    final size = empty ? null : estimatedBatchBytes([s], _options);
    return CheckboxListTile(
      key: Key('batch-song-${s.id}'),
      value: !empty && _selected.contains(s.id),
      onChanged: empty || _busy ? null : (v) => _toggle(s, v ?? false),
      controlAffinity: ListTileControlAffinity.leading,
      activeColor: Palette.red,
      title: Text(s.name.isEmpty ? 'Untitled' : s.name, maxLines: 1, overflow: TextOverflow.ellipsis),
      subtitle: Text(
        empty
            ? 'No sections yet'
            : '${s.sections.length} ${s.sections.length == 1 ? 'section' : 'sections'} · ${formatDuration(s.duration)} · about ${formatBytes(size!)}',
        style: t.textTheme.bodySmall?.copyWith(color: t.colorScheme.onSurfaceVariant),
      ),
    );
  }
}
