import 'package:flutter/material.dart';

import '../engine/models.dart' show CueWord;
import '../state/metronome_controller.dart';

/// "Off", "Counting", "Sections" or "Counting, sections".
String voiceSummary(MetronomeController c) {
  final counting = c.voiceEnabled;
  final announcing = c.cuesEnabled && c.cuesAvailable;
  final what = c.voiceCountInOnly ? 'Count-in' : 'Counting';
  if (counting && announcing) return '$what, sections';
  if (counting) return what;
  if (announcing) return 'Sections';
  return 'Off';
}

/// Switches and volume for the spoken counts and section announcements.
class VoiceSettings extends StatelessWidget {
  const VoiceSettings({super.key, required this.controller});
  final MetronomeController controller;

  @override
  Widget build(BuildContext context) {
    final c = controller;
    final active = c.voiceEnabled || (c.cuesEnabled && c.cuesAvailable);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (c.voiceAvailable)
          SwitchListTile(
            key: const Key('voice-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Count the beats'),
            subtitle: const Text('Says "one, two, three, four…" on every beat'),
            value: c.voiceEnabled,
            onChanged: c.setVoiceEnabled,
          ),
        if (c.voiceAvailable)
          SwitchListTile(
            key: const Key('count-in-only-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Only during the count-in'),
            subtitle: const Text(
              'Counts you in, then stays quiet while the song plays',
            ),
            value: c.voiceCountInOnly,
            onChanged: c.voiceEnabled ? c.setVoiceCountInOnly : null,
          ),
        if (c.cuesAvailable)
          SwitchListTile(
            key: const Key('cues-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Announce song sections'),
            subtitle: const Text(
              'Says "chorus", "break", … just before a section starts',
            ),
            value: c.cuesEnabled,
            onChanged: c.setCuesEnabled,
          ),
        Row(
          children: [
            const SizedBox(width: 64, child: Text('Volume')),
            Expanded(
              child: Slider(
                key: const Key('voice-volume'),
                value: c.voiceGain,
                min: 0,
                max: 1.5,
                divisions: 30,
                onChanged: active ? c.setVoiceGain : null,
              ),
            ),
            IconButton.filledTonal(
              key: const Key('voice-preview'),
              tooltip: 'Hear the voice',
              onPressed: !active
                  ? null
                  : (c.voiceEnabled
                        ? c.previewVoice
                        : () => c.previewCue(CueWord.chorus)),
              icon: const Icon(Icons.record_voice_over),
            ),
          ],
        ),
        if (c.voiceAvailable)
          SwitchListTile(
            key: const Key('click-switch'),
            contentPadding: EdgeInsets.zero,
            title: const Text('Play the click as well'),
            value: !c.clickMuted,
            onChanged: c.voiceEnabled ? (on) => c.setClickMuted(!on) : null,
          ),
      ],
    );
  }
}
