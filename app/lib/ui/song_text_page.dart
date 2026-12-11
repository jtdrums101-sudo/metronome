import 'package:flutter/material.dart';

import '../engine/models.dart';
import '../songs/song.dart';
import '../songs/song_text.dart';
import '../state/songs_controller.dart';
import '../theme/app_theme.dart';
import 'breakpoints.dart';
import 'keyboard.dart';
import 'section_strip.dart';
import 'settings_sheet.dart';
import 'select_all_on_focus.dart';

/// Make a song by typing its structure, for example `Intro 4, Verse 16, Chorus 16`.
/// A live preview shows what will be created; "Create song" saves it and the caller opens
/// it in the editor (the page pops with the new [Song]).
class SongTextPage extends StatefulWidget {
  const SongTextPage({super.key, required this.songs, this.initialText = ''});
  final SongsController songs;
  final String initialText;

  @override
  State<SongTextPage> createState() => _SongTextPageState();
}

class _SongTextPageState extends State<SongTextPage> {
  late final TextEditingController _text = TextEditingController(
    text: widget.initialText,
  );
  final TextEditingController _name = TextEditingController(text: 'New song');
  final FocusNode _textFocus = FocusNode();

  ParsedSongText get _parsed => parseSongText(_text.text);

  @override
  void dispose() {
    _text.dispose();
    _name.dispose();
    _textFocus.dispose();
    super.dispose();
  }

  /// Adds [piece] to the end of the text, with a separator when the last section is unfinished.
  void _append(String piece) {
    var t = _text.text.replaceAll(RegExp(r'[ \t]+$'), '');
    if (t.isNotEmpty && !RegExp(r'[,;|\n]$').hasMatch(t) && piece != 'x2')
      t += ',';
    final sep = t.isEmpty || t.endsWith('\n') ? '' : ' ';
    final text = '$t$sep$piece ';
    setState(() {
      _text.value = TextEditingValue(
        text: text,
        selection: TextSelection.collapsed(offset: text.length),
      );
    });
    _textFocus.requestFocus();
  }

  void _create(ParsedSongText p) {
    final name = _name.text.trim().isEmpty ? 'New song' : _name.text.trim();
    final song = Song(
      id: widget.songs.newId(),
      name: name,
      sections: p.sections,
    );
    widget.songs.importSong(song);
    Navigator.of(context).pop(song);
  }

  void _help() {
    showSettingsSheet(
      context,
      title: 'How to type a song',
      listenable: ValueNotifier(0),
      showDone: true,
      body: (ctx) {
        final t = Theme.of(ctx);
        Widget line(String code, String what) => Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 128,
                child: Text(
                  code,
                  style: t.textTheme.bodyMedium?.copyWith(
                    fontFamily: 'monospace',
                  ),
                ),
              ),
              Expanded(
                child: Text(
                  what,
                  style: t.textTheme.bodySmall?.copyWith(
                    color: t.colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
            ],
          ),
        );
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'Separate sections with commas or new lines.',
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            line(
              'Verse 16',
              'A section and its length in bars. Leave the length off for the usual one.',
            ),
            line('Chorus 16 x2', 'Repeat a section.'),
            line(
              'Bridge 8 @140',
              'Its own tempo. @120-140 is a gradual change.',
            ),
            line('Outro 4 7/8', 'Its own time signature.'),
            line(
              'Count-in 2 Intro 8',
              'A 2-bar count-in before the intro, and only the intro.',
            ),
            line(
              '128 bpm 4/4',
              'On its own, sets the tempo and meter from there on (at the start: the whole song).',
            ),
            const SizedBox(height: 4),
            Text(
              'Intro, Verse, Pre-chorus, Chorus, Bridge, Solo, Break, Fill, Outro and End are announced by the voice.',
              style: t.textTheme.bodySmall?.copyWith(
                color: t.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final p = _parsed;
    final song = Song(id: 'preview', name: _name.text, sections: p.sections);
    final colors = sectionColorIndexes(p.sections);
    final canCreate = p.sections.isNotEmpty;
    final anyAssumed = p.assumedBars.any((a) => a);
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: const Text('Type your song'),
        actions: [
          IconButton(
            key: const Key('type-help'),
            tooltip: 'How to type a song',
            onPressed: _help,
            icon: const Icon(Icons.help_outline),
          ),
        ],
      ),
      bottomNavigationBar: Material(
        color: cs.surfaceContainerLowest,
        child: SafeArea(
          child: Center(
            heightFactor: 1,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 640),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: _bottomBar(context, p, song, canCreate),
              ),
            ),
          ),
        ),
      ),
      body: centeredColumn(
        640,
        const EdgeInsets.fromLTRB(20, 8, 20, 24),
        (padding) => ListView(
          padding: padding,
          children: [
            SelectAllOnFocus(child: TextField(
              key: const Key('type-name'),
              controller: _name,
              onChanged: (_) => setState(() {}),
              onTapOutside: closeKeyboard,
              textInputAction: TextInputAction.next,
              decoration: const InputDecoration(labelText: 'Song name'),
            )),
            const SizedBox(height: 16),
            TextField(
              key: const Key('song-text'),
              controller: _text,
              focusNode: _textFocus,
              onChanged: (_) => setState(() {}),
              onTapOutside: closeKeyboard,
              minLines: 4,
              maxLines: 10,
              keyboardType: TextInputType.multiline,
              textInputAction: TextInputAction.newline,
              autocorrect: false,
              enableSuggestions: false,
              decoration: const InputDecoration(
                labelText: 'Structure',
                alignLabelWithHint: true,
                hintText: '128 bpm 4/4\nIntro 4, Verse 16, Chorus 16, Verse 16, Chorus 16, Bridge 8, Chorus 16, Outro 4',
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final c in CueWord.values)
                  ActionChip(
                    key: Key('chip-${c.name}'),
                    label: Text(c.label),
                    onPressed: () => _append(c.label),
                  ),
                ActionChip(
                  key: const Key('chip-countin'),
                  avatar: const Icon(Icons.timer_outlined, size: 16),
                  label: const Text('Count-in'),
                  onPressed: () => _append('Count-in 2'),
                ),
                ActionChip(
                  key: const Key('chip-repeat'),
                  label: const Text('x2'),
                  onPressed: () => _append('x2'),
                ),
              ],
            ),
            const SizedBox(height: 20),
            if (p.sections.isNotEmpty) ...[
              SectionStrip(song: song, height: 14),
              const SizedBox(height: 12),
              for (var i = 0; i < p.sections.length; i++)
                _row(context, p, i, colors[i]),
              if (anyAssumed)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    '"usual" means no length was typed, so the usual one for that name is used.',
                    key: const Key('type-usual-note'),
                    style: t.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                ),
            ] else
              Text(
                'Type a few sections, or tap the names above. You can fine-tune everything afterwards.',
                key: const Key('type-empty'),
                style: t.textTheme.bodyMedium?.copyWith(
                  color: cs.onSurfaceVariant,
                ),
              ),
            if (p.issues.isNotEmpty) ...[
              const SizedBox(height: 12),
              for (final issue in p.issues)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.error_outline, size: 16, color: cs.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          issue.message,
                          key: const Key('type-issue'),
                          style: t.textTheme.bodySmall?.copyWith(
                            color: cs.error,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ],
        ),
      ),
    );
  }

  /// Summary and Create button: side by side normally, stacked when the screen is narrow or the text huge.
  Widget _bottomBar(
    BuildContext context,
    ParsedSongText p,
    Song song,
    bool canCreate,
  ) {
    final t = Theme.of(context);
    final stacked =
        MediaQuery.sizeOf(context).width < 420 ||
        MediaQuery.textScalerOf(context).scale(1) > 1.15;
    final summary = Text(
      canCreate
          ? '${p.sections.length} ${p.sections.length == 1 ? 'section' : 'sections'} · ${song.totalBars} bars · ${formatDuration(song.duration)}'
          : 'Type at least one section',
      key: const Key('type-summary'),
      style: t.textTheme.titleSmall,
    );
    final button = FilledButton.icon(
      key: const Key('type-create'),
      onPressed: canCreate ? () => _create(p) : null,
      icon: const Icon(Icons.check),
      label: const Text('Create song'),
    );
    if (stacked) {
      return Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [summary, const SizedBox(height: 8), button],
      );
    }
    return Row(
      children: [
        Expanded(child: summary),
        const SizedBox(width: 16),
        button,
      ],
    );
  }

  Widget _row(BuildContext context, ParsedSongText p, int i, int colorIndex) {
    final t = Theme.of(context);
    final cs = t.colorScheme;
    final s = p.sections[i];
    final first = p.sections.first;
    final bits = <String>[
      '${s.bars} bars${p.assumedBars[i] ? ' (usual)' : ''}',
      if (s.isRamp)
        '${s.bpmStart.round()} to ${s.bpmEnd.round()} BPM'
      else if (s.bpmStart != p.defaultBpm)
        '${s.bpmStart.round()} BPM',
      if (s.num != 4 || s.den != 4 || s.num != first.num || s.den != first.den)
        '${s.num}/${s.den}',
    ];
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Card(
        key: Key('type-row-$i'),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 12,
                height: 12,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Palette.section(colorIndex),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.name, style: t.textTheme.titleSmall),
                    Text(
                      bits.join(' · '),
                      style: t.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                    // under the text, so a narrow screen never pushes it past the edge
                    if (s.countInBars > 0)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Chip(
                          key: Key('type-countin-$i'),
                          visualDensity: VisualDensity.compact,
                          avatar: const Icon(Icons.timer_outlined, size: 14),
                          label: Text('Count-in ${s.countInBars}'),
                        ),
                      ),
                  ],
                ),
              ),
              if (s.cue != null)
                Padding(
                  padding: const EdgeInsets.only(left: 6),
                  child: Icon(
                    Icons.record_voice_over,
                    size: 16,
                    color: Palette.redTint,
                    semanticLabel: 'Announced by the voice',
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
