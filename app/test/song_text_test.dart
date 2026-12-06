import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/songs/song_text.dart';

List<String> names(ParsedSongText p) => [for (final s in p.sections) s.name];
List<int> bars(ParsedSongText p) => [for (final s in p.sections) s.bars];
List<int> countIns(ParsedSongText p) => [
  for (final s in p.sections) s.countInBars,
];

void main() {
  test(
    'Riff, Breakdown and Turnaround are announced and have usual lengths',
    () {
      final p = parseSongText('Riff, Breakdown, turn-around 2, Riff 2');
      expect(
        [for (final s in p.sections) s.cue],
        [CueWord.riff, CueWord.breakdown, CueWord.turnaround, CueWord.riff],
      );
      expect(bars(p).first, 4);
      expect(bars(p)[1], 8);
      expect(CueWord.turnaround.label, 'Turnaround');
      expect(parseSongText('Turnaround').sections.single.bars, 2);
      for (final c in CueWord.values) {
        expect(
          usualBars.containsKey(c),
          isTrue,
          reason: '${c.label} needs a usual length',
        );
      }
    },
  );

  group('sections and their lengths', () {
    test('names and bars, separated by commas', () {
      final p = parseSongText('Intro 4, Verse 16, Chorus 16, Outro 4');
      expect(names(p), ['Intro', 'Verse', 'Chorus', 'Outro']);
      expect(bars(p), [4, 16, 16, 4]);
      expect(p.issues, isEmpty);
      expect(p.assumedBars, [false, false, false, false]);
    });

    test('commas, semicolons, bars and new lines all separate sections', () {
      final p = parseSongText(
        'Intro 4; Verse 8 | Chorus 8\nBridge 4,\n\nOutro 2',
      );
      expect(names(p), ['Intro', 'Verse', 'Chorus', 'Bridge', 'Outro']);
      expect(bars(p), [4, 8, 8, 4, 2]);
    });

    test('every voice cue can be typed, in any case and spelling', () {
      final p = parseSongText(
        'intro 1, VERSE 1, Pre-chorus 1, pre chorus 1, prechorus 1, Chorus 1, bridge 1, Solo 1, Break 1, Fill 1, Outro 1, END 1',
      );
      expect(p.sections.map((s) => s.cue), [
        CueWord.intro,
        CueWord.verse,
        CueWord.preChorus,
        CueWord.preChorus,
        CueWord.preChorus,
        CueWord.chorus,
        CueWord.bridge,
        CueWord.solo,
        CueWord.breakSection,
        CueWord.fill,
        CueWord.outro,
        CueWord.end,
      ]);
      expect(names(p), [
        'Intro',
        'Verse',
        'Pre-chorus',
        'Pre-chorus',
        'Pre-chorus',
        'Chorus',
        'Bridge',
        'Solo',
        'Break',
        'Fill',
        'Outro',
        'End',
      ], reason: 'recognised names are written the usual way');
    });

    test('a name that is not a voice cue is kept as typed, with no cue', () {
      final p = parseSongText('guitar solo 8, Verse 4');
      expect(names(p), ['Guitar solo', 'Verse']);
      expect(p.sections.first.cue, isNull);
      expect(p.sections.last.cue, CueWord.verse);
    });

    test('without a number the usual length for the name is used, and marked as assumed', () {
      final p = parseSongText(
        'Intro, Verse, Pre-chorus, Chorus, Bridge, Solo, Break, Fill, Outro, End, Whatever',
      );
      expect(bars(p), [4, 16, 8, 16, 8, 16, 2, 1, 4, 1, 8]);
      expect(p.assumedBars.every((a) => a), isTrue);
      expect(parseSongText('Verse 12').assumedBars, [false]);
    });

    test('"bars" after the number is allowed', () {
      expect(bars(parseSongText('Verse 12 bars, Chorus 8 bar')), [12, 8]);
    });

    test('x2 and 2x repeat a section', () {
      final p = parseSongText('Verse 16 x2, Chorus 8 2x, Outro 4');
      expect(names(p), ['Verse', 'Verse', 'Chorus', 'Chorus', 'Outro']);
      expect(bars(p), [16, 16, 8, 8, 4]);
    });

    test('empty and blank text give nothing', () {
      for (final t in ['', '   ', ',,,', '\n\n']) {
        final p = parseSongText(t);
        expect(p.sections, isEmpty, reason: '"$t"');
        expect(p.issues, isEmpty);
      }
    });
  });

  group('count-in: only where it is asked for', () {
    test('nothing gets a count-in by default, not even the first section', () {
      final p = parseSongText('Intro 8, Verse 16, Chorus 16');
      expect(countIns(p), [0, 0, 0]);
    });

    test('"Count-in 2 Intro 8" is an 8-bar intro with a 2-bar count-in, and nothing else counts in', () {
      final p = parseSongText(
        'Count-in 2 Intro 8, Verse 16, Chorus 16, Outro 4',
      );
      expect(names(p), ['Intro', 'Verse', 'Chorus', 'Outro']);
      expect(bars(p), [8, 16, 16, 4]);
      expect(countIns(p), [2, 0, 0, 0]);
      expect(p.issues, isEmpty);
    });

    test(
      'the count-in can come after the section instead, or be written ci2',
      () {
        expect(countIns(parseSongText('Intro 8 count-in 2, Verse 16')), [2, 0]);
        expect(countIns(parseSongText('Intro 8 ci2, Verse 16')), [2, 0]);
        expect(countIns(parseSongText('ci 3 Intro 8, Verse 16')), [3, 0]);
        expect(countIns(parseSongText('Count in 2 Intro 8')), [
          2,
        ], reason: 'with a space, too');
        expect(countIns(parseSongText('COUNT-IN 2 Intro 8')), [2]);
      },
    );

    test('a count-in with no number is one bar', () {
      final p = parseSongText('Count-in Intro 8, Verse 16');
      expect(countIns(p), [1, 0]);
      expect(bars(p), [8, 16], reason: 'the 8 is still the intro length');
    });

    test('a count-in can be asked for on any section, each on its own', () {
      final p = parseSongText(
        'Intro 4, Count-in 1 Verse 16, Chorus 16, Count-in 2 Bridge 8, Outro 4',
      );
      expect(countIns(p), [0, 1, 0, 2, 0]);
    });

    test('a repeated section counts in only the first time', () {
      final p = parseSongText('Count-in 2 Verse 16 x3, Chorus 8');
      expect(names(p), ['Verse', 'Verse', 'Verse', 'Chorus']);
      expect(countIns(p), [2, 0, 0, 0]);
    });

    test('too long a count-in is cut to 8 bars, with a note', () {
      final p = parseSongText('Count-in 12 Intro 4');
      expect(countIns(p), [8]);
      expect(p.issues.single.message, contains('at most 8'));
    });

    test('a section called "Citadel" does not read as a count-in', () {
      final p = parseSongText('Citadel 8');
      expect(names(p), ['Citadel']);
      expect(countIns(p), [0]);
    });
  });

  group('tempo and meter', () {
    test('a header sets the tempo and meter for the whole song', () {
      final p = parseSongText('128 bpm 4/4\nIntro 4, Verse 16');
      expect(p.defaultBpm, 128);
      expect(p.sections.map((s) => s.bpmStart), [128, 128]);
      expect(p.sections.map((s) => s.num), [4, 4]);
    });

    test('without a header: 120 BPM in 4/4', () {
      final p = parseSongText('Verse 8');
      expect(p.sections.single.bpmStart, 120);
      expect(p.defaultBpm, 120);
      expect(p.sections.single.num, 4);
      expect(p.sections.single.den, 4);
    });

    test('tempo forms: @140, 140 bpm, and a header on its own line', () {
      expect(parseSongText('@100\nVerse 8').defaultBpm, 100);
      expect(parseSongText('100 bpm, Verse 8').defaultBpm, 100);
      expect(parseSongText('100bpm\nVerse 8').defaultBpm, 100);
      expect(parseSongText('90 BPM 3/4, Verse 8').sections.single.num, 3);
    });

    test('a section can have its own tempo', () {
      final p = parseSongText('120 bpm\nVerse 16, Bridge 8 @140, Chorus 16');
      expect(p.sections.map((s) => s.bpmStart), [120, 140, 120]);
      final q = parseSongText('Bridge 8 140 bpm');
      expect(q.sections.single.bpmStart, 140);
    });

    test('@120-140 is a gradual change', () {
      final s = parseSongText('Build 8 @120-140').sections.single;
      expect(s.bpmStart, 120);
      expect(s.bpmEnd, 140);
      expect(s.isRamp, isTrue);
    });

    test('a section can have its own time signature', () {
      final p = parseSongText('4/4\nVerse 8, Bridge 4 7/8, Chorus 8');
      expect(p.sections.map((s) => '${s.num}/${s.den}'), ['4/4', '7/8', '4/4']);
    });

    test(
      'a tempo or meter on its own later in the song applies from there on',
      () {
        final p = parseSongText(
          '100 bpm\nVerse 8, 140 bpm, Chorus 8, Outro 4, 3/4, Coda 4',
        );
        expect(p.sections.map((s) => s.bpmStart), [100, 140, 140, 140]);
        expect(p.sections.map((s) => s.num), [4, 4, 4, 3]);
        expect(p.defaultBpm, 100, reason: 'the song starts at 100');
      },
    );

    test('a tempo written with a section applies to that section only', () {
      final p = parseSongText('100 bpm, Verse 8 @90, Chorus 8');
      expect(p.sections.map((s) => s.bpmStart), [90, 100]);
    });

    test(
      'combined: count-in, bars, tempo, meter and repeat on one section',
      () {
        final s = parseSongText('Count-in 2 Verse 12 @95 6/8 x2').sections;
        expect(s.length, 2);
        expect(s.first.countInBars, 2);
        expect(s.first.bars, 12);
        expect(s.first.bpmStart, 95);
        expect('${s.first.num}/${s.first.den}', '6/8');
        expect(s.last.countInBars, 0);
        expect(s.last.bpmStart, 95);
      },
    );
  });

  group('mistakes are explained and never lose the rest', () {
    test('a part with no name is reported and skipped', () {
      final p = parseSongText('Intro 4, 16, Verse 8');
      expect(names(p), ['Intro', 'Verse']);
      expect(p.issues.single.message, contains('needs a section name'));
      expect(p.issues.single.token, '16');
    });

    test('out-of-range numbers are brought into range, with a note', () {
      final p = parseSongText(
        'Verse 5000, Chorus 8 @10, Bridge 8 @999, Solo 4 5/3',
      );
      expect(p.sections.first.bars, 999);
      expect(p.sections[1].bpmStart, 20);
      expect(p.sections[2].bpmStart, 300);
      expect(
        p.sections[3].num,
        4,
        reason: '5/3 is not a meter: the song default stays',
      );
      expect(p.issues.length, 4);
    });

    test('x0 is written once; huge repeats and huge songs are limited', () {
      expect(parseSongText('Verse 8 x0').sections.length, 1);
      expect(parseSongText('Verse 8 x500').sections.length, 32);
      final long = parseSongText(List.filled(150, 'Verse 1').join(', '));
      expect(long.sections.length, 100);
      expect(long.issues.any((i) => i.message.contains('up to 100')), isTrue);
    });

    test('a bare tempo outside the range is reported and ignored', () {
      final p = parseSongText('900 bpm, Verse 8');
      expect(p.issues.single.message, contains('between 20 and 300'));
      expect(p.sections.single.bpmStart, 120);
    });

    test('odd text never throws', () {
      for (final t in [
        '@@@',
        '/// ///',
        'x2',
        '4/4 4/4 4/4',
        'Verse @',
        '12 / 8',
        '—',
        'Verse 8 x',
        'ci',
        '1,2,3,4',
        'Verse\t8',
        'Ünïcode 8',
        '🙂 4',
        'Verse -3',
        'count-in',
        'Intro 8 @-',
        '99999999999999999999',
      ]) {
        expect(() => parseSongText(t), returnsNormally, reason: '"$t"');
      }
    });

    test('every section it produces is valid for the engine', () {
      final p = parseSongText(
        'Count-in 99 Intro 5000 @1 3/99, Verse 0, Chorus -1 x99, 7/8, Bridge',
      );
      for (final s in p.sections) {
        expect(s.bars, inInclusiveRange(1, 999));
        expect(s.bpmStart, inInclusiveRange(20, 300));
        expect(s.countInBars, inInclusiveRange(0, 8));
        expect(s.num, inInclusiveRange(1, 16));
        expect([2, 4, 8, 16], contains(s.den));
      }
    });
  });

  test('the example from the mock-up reads as intended', () {
    final p = parseSongText(
      '128 bpm 4/4\nIntro 4, Verse 16, Chorus 16, Verse 16, Chorus 16\nBridge 8 @140, Chorus 16 x2, Outro 4',
    );
    expect(names(p), [
      'Intro',
      'Verse',
      'Chorus',
      'Verse',
      'Chorus',
      'Bridge',
      'Chorus',
      'Chorus',
      'Outro',
    ]);
    expect(
      bars(p).fold<int>(0, (a, b) => a + b),
      4 + 16 + 16 + 16 + 16 + 8 + 16 + 16 + 4,
    );
    expect(p.sections[5].bpmStart, 140);
    expect(countIns(p).every((c) => c == 0), isTrue);
  });
}
