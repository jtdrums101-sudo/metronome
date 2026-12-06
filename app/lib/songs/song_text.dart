/// Reads a song written as text, for example
///
///     128 bpm 4/4
///     Count-in 2 Intro 8, Verse 16, Chorus 16 x2, Bridge 8 @140, Outro 4
///
/// into sections. Sections are separated by commas, semicolons, `|` or new lines.
///
/// A section is a name plus any of these, in any order:
///   * a number of bars (`Verse 16`; without one, the usual length for that name is used),
///   * `x2` or `2x` to repeat it,
///   * `@140` for its own tempo, `@120-140` for a gradual change (`140 bpm` works too),
///   * `7/8` for its own time signature,
///   * `count-in 2` (or `ci2`, or just `count-in` for one bar) for a count-in before it.
///
/// A count-in belongs to the one section it is written on. Nothing gets a count-in unless
/// it is asked for, and a repeated section counts in only the first time.
///
/// A part with no section name that gives a tempo or a time signature (`128 bpm`, `3/4`)
/// sets it for everything after it (at the start: for the whole song).
library;

import '../engine/models.dart';
import 'song.dart';

class TextIssue {
  const TextIssue(this.token, this.message);

  /// The part of the text this is about.
  final String token;
  final String message;
}

class ParsedSongText {
  const ParsedSongText({
    required this.sections,
    required this.assumedBars,
    required this.issues,
    required this.defaultBpm,
  });

  final List<SongSection> sections;

  /// For each section: its length was not written, so the usual one for its name was used.
  final List<bool> assumedBars;
  final List<TextIssue> issues;

  /// The tempo given at the start (120 if none was).
  final double defaultBpm;
}

/// The usual length of a section, by name.
const usualBars = <CueWord, int>{
  CueWord.intro: 4,
  CueWord.verse: 16,
  CueWord.preChorus: 8,
  CueWord.chorus: 16,
  CueWord.bridge: 8,
  CueWord.solo: 16,
  CueWord.breakSection: 2,
  CueWord.fill: 1,
  CueWord.outro: 4,
  CueWord.end: 1,
  CueWord.riff: 4,
  CueWord.breakdown: 8,
  CueWord.turnaround: 2,
};

const _fallbackBars = 8;
const _maxSections = 100;
const _maxRepeat = 32;

/// The voice cue a section name stands for, or null ("Pre-chorus", "pre chorus" and
/// "PRECHORUS" are all the same).
CueWord? cueForName(String name) {
  final k = name.toLowerCase().replaceAll(RegExp(r'[\s\-_]+'), '');
  for (final c in CueWord.values) {
    if (c.label.toLowerCase().replaceAll('-', '') == k) return c;
  }
  return null;
}

String _tidyName(String name) {
  final n = name
      .replaceAll(RegExp(r'^[\s\-:.]+|[\s\-:.]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ');
  if (n.isEmpty) return n;
  return n[0].toUpperCase() + n.substring(1);
}

ParsedSongText parseSongText(String text) {
  final sections = <SongSection>[];
  final assumed = <bool>[];
  final issues = <TextIssue>[];
  var bpm = 120.0, startBpm = 120.0;
  var num = 4, den = 4;
  var sawStartTempo = false;

  final tokens = text
      .split(RegExp(r'[\n,;|]+'))
      .map((t) => t.trim())
      .where((t) => t.isNotEmpty);
  for (final token in tokens) {
    var r = ' $token ';

    int? countIn;
    var m = RegExp(
      r'\b(?:count[\s\-]*in|ci)(?:\s*(\d+))?(?![a-z])',
      caseSensitive: false,
    ).firstMatch(r);
    if (m != null) {
      countIn = m.group(1) == null ? 1 : int.parse(m.group(1)!);
      r = r.replaceRange(m.start, m.end, ' ');
    }

    double? tempoStart, tempoEnd;
    m =
        RegExp(r'@\s*(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?').firstMatch(r) ??
        RegExp(
          r'\b(\d{1,3})(?:\s*[-–]\s*(\d{1,3}))?\s*bpm\b',
          caseSensitive: false,
        ).firstMatch(r);
    if (m != null) {
      tempoStart = double.parse(m.group(1)!);
      if (m.group(2) != null) tempoEnd = double.parse(m.group(2)!);
      r = r.replaceRange(m.start, m.end, ' ');
    }

    int? mNum, mDen;
    m = RegExp(r'\b(\d{1,2})\s*/\s*(\d{1,2})\b').firstMatch(r);
    if (m != null) {
      mNum = int.parse(m.group(1)!);
      mDen = int.parse(m.group(2)!);
      r = r.replaceRange(m.start, m.end, ' ');
    }

    var repeat = 1;
    var sawRepeat = false;
    m =
        RegExp(r'\bx\s*(\d{1,3})\b', caseSensitive: false).firstMatch(r) ??
        RegExp(r'\b(\d{1,3})\s*x\b', caseSensitive: false).firstMatch(r);
    if (m != null) {
      repeat = int.parse(m.group(1)!);
      sawRepeat = true;
      r = r.replaceRange(m.start, m.end, ' ');
    }

    int? bars;
    m = RegExp(
      r'\b(\d{1,4})\b(?:\s*bars?\b)?',
      caseSensitive: false,
    ).firstMatch(r);
    if (m != null) {
      bars = int.parse(m.group(1)!);
      r = r.replaceRange(m.start, m.end, ' ');
    }
    r = r.replaceAll(RegExp(r'\bbars?\b', caseSensitive: false), ' ');

    final name = _tidyName(r);

    // a tempo or time signature on its own: the default from here on
    if (name.isEmpty) {
      final onlyDefault =
          (tempoStart != null || mNum != null) &&
          bars == null &&
          countIn == null &&
          !sawRepeat;
      if (!onlyDefault) {
        issues.add(
          TextIssue(token, '"$token" needs a section name, such as Verse'),
        );
        continue;
      }
      if (tempoStart != null) {
        if (tempoStart < minSongBpm || tempoStart > maxSongBpm) {
          issues.add(
            TextIssue(
              token,
              'Tempo must be between ${minSongBpm.round()} and ${maxSongBpm.round()} BPM',
            ),
          );
        } else {
          bpm = tempoStart;
          if (!sawStartTempo && sections.isEmpty) {
            startBpm = tempoStart;
            sawStartTempo = true;
          }
        }
      }
      if (mNum != null) {
        if (_validMeter(mNum, mDen!)) {
          num = mNum;
          den = mDen;
        } else {
          issues.add(
            TextIssue(
              token,
              '$mNum/$mDen is not a time signature the metronome plays',
            ),
          );
        }
      }
      continue;
    }

    if (sections.length >= _maxSections) {
      issues.add(
        TextIssue(
          token,
          'A song can have up to $_maxSections sections; the rest were left out',
        ),
      );
      break;
    }
    final cue = cueForName(name);
    var wasAssumed = false;
    if (bars == null) {
      bars = cue != null ? usualBars[cue]! : _fallbackBars;
      wasAssumed = true;
    }
    if (bars < 1 || bars > maxBars) {
      issues.add(
        TextIssue(
          token,
          'Bars must be between 1 and $maxBars: "$name" was set to ${bars.clamp(1, maxBars)}',
        ),
      );
      bars = bars.clamp(1, maxBars);
    }
    var s = tempoStart ?? bpm;
    var e = tempoEnd ?? s;
    if (s < minSongBpm || s > maxSongBpm || e < minSongBpm || e > maxSongBpm) {
      issues.add(
        TextIssue(
          token,
          'Tempo must be between ${minSongBpm.round()} and ${maxSongBpm.round()} BPM',
        ),
      );
      s = s.clamp(minSongBpm, maxSongBpm);
      e = e.clamp(minSongBpm, maxSongBpm);
    }
    var secNum = num, secDen = den;
    if (mNum != null) {
      if (_validMeter(mNum, mDen!)) {
        secNum = mNum;
        secDen = mDen;
      } else {
        issues.add(
          TextIssue(
            token,
            '$mNum/$mDen is not a time signature the metronome plays',
          ),
        );
      }
    }
    var ci = countIn ?? 0;
    if (ci > 8) {
      issues.add(
        TextIssue(token, 'A count-in is at most 8 bars: "$name" was set to 8'),
      );
      ci = 8;
    }
    if (repeat < 1) {
      issues.add(
        TextIssue(token, 'A repeat needs at least 1: "$name" is written once'),
      );
      repeat = 1;
    }
    if (repeat > _maxRepeat) {
      issues.add(
        TextIssue(token, 'A section repeats at most $_maxRepeat times'),
      );
      repeat = _maxRepeat;
    }
    for (var i = 0; i < repeat && sections.length < _maxSections; i++) {
      sections.add(
        SongSection(
          name: cue?.label ?? name,
          bars: bars,
          bpmStart: s,
          bpmEnd: e,
          num: secNum,
          den: secDen,
          countInBars: i == 0 ? ci : 0, // a repeat does not count in again
          cue: cue,
        ),
      );
      assumed.add(wasAssumed);
    }
  }
  return ParsedSongText(
    sections: sections,
    assumedBars: assumed,
    issues: issues,
    defaultBpm: startBpm,
  );
}

bool _validMeter(int n, int d) =>
    n >= 1 && n <= 16 && const [2, 4, 8, 16].contains(d);
