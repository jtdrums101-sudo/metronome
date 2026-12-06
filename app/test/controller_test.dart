import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/engine/models.dart';
import 'package:metronome_app/engine/sound_library.dart';
import 'package:metronome_app/state/meter.dart';
import 'package:metronome_app/state/metronome_controller.dart';
import 'package:metronome_app/ui/voice_settings.dart' show voiceSummary;

const testLibrary = SoundLibrary([
  SoundEntry(
    slug: 'woodblock-classic',
    name: 'Woodblock',
    category: 'Woodblock',
    engineId: 0,
  ),
  SoundEntry(
    slug: 'cowbell-open',
    name: 'Cowbell',
    category: 'Metal',
    engineId: 1,
  ),
  SoundEntry(slug: 'claves-dry', name: 'Claves', category: 'Wood', engineId: 2),
]);

void main() {
  late FakeEngine engine;
  late MetronomeController c;

  setUp(() {
    engine = FakeEngine();
    c = MetronomeController(engine, testLibrary);
  });
  tearDown(() => c.dispose());

  test(
    'pushes default roles and an endless 4/4 song to the engine on creation',
    () {
      expect(engine.roles.length, SoundRole.values.length);
      expect(engine.song.single.bars, 0);
      expect(engine.song.single.bpmStart, 120);
      expect(engine.song.single.countInBars, 0);
    },
  );

  test('bpm is clamped and forwarded', () {
    c.setBpm(5);
    expect(c.bpm, minBpm);
    c.setBpm(999);
    expect(c.bpm, maxBpm);
    c.setBpm(90);
    expect(engine.song.single.bpmStart, 90);
    c.nudgeBpm(-1);
    expect(c.bpm, 89);
  });

  test('tap tempo averages intervals and resets after a pause', () {
    final t0 = DateTime(2026, 1, 1, 12);
    for (var i = 0; i < 5; i++) {
      c.tapTempo(t0.add(Duration(milliseconds: 500 * i)));
    }
    expect(c.bpm, 120);
    // 3 s pause: starts over, a single tap must not change the tempo
    c.tapTempo(t0.add(const Duration(seconds: 10)));
    expect(c.bpm, 120);
    c.tapTempo(t0.add(const Duration(seconds: 10, milliseconds: 1000)));
    expect(c.bpm, 60);
  });

  test('every meter starts straight; a grouping is a choice, and a new meter resets it', () {
    c.setSignature(7, 8);
    expect(c.groups, isEmpty, reason: 'only the first beat is accented');
    expect(engine.song.single.groups, isEmpty);
    c.setGroups([2, 2, 3]);
    expect(engine.song.single.groups, [2, 2, 3]);
    c.setGroups(const []); // back to straight
    expect(engine.song.single.groups, isEmpty);
    c.setGroups([3, 2, 2]);
    c.setSignature(8, 8);
    expect(
      c.groups,
      isEmpty,
      reason: 'changing the meter clears the old grouping',
    );
    c.setSignature(6, 8);
    expect(c.groups, isEmpty);
    c.setSignature(4, 4);
    expect(c.groups, isEmpty);
  });

  test('8/8 is among the suggested signatures, next to 7/8 and 12/8', () {
    expect(meterPresets, contains((8, 8)));
    expect(
      meterPresets.toSet().length,
      meterPresets.length,
      reason: 'no duplicates',
    );
    final i = meterPresets.indexOf((8, 8));
    expect(meterPresets[i - 1], (7, 8));
    expect(meterPresets[i + 1], (12, 8));
  });

  test('every grouping option adds up to its numerator', () {
    for (var n = 1; n <= 16; n++) {
      for (final d in allowedDenominators) {
        for (final g in groupingOptions(n, d)) {
          expect(g.fold<int>(0, (a, b) => a + b), n, reason: '$n/$d $g');
          expect(g.length, lessThanOrEqualTo(8));
        }
      }
    }
  });

  test('count-in only appears in the song when enabled', () {
    c.setCountInBars(2);
    expect(engine.song.single.countInBars, 0);
    c.setCountInEnabled(true);
    expect(engine.song.single.countInBars, 2);
    c.setCountInEnabled(false);
    expect(engine.song.single.countInBars, 0);
  });

  group('voice count', () {
    late FakeEngine e2;
    late MetronomeController vc;
    setUp(() {
      e2 = FakeEngine();
      vc = MetronomeController(
        e2,
        testLibrary,
        voice: const VoiceLibrary([10, 11, 12, 13]),
      );
    });
    tearDown(() => vc.dispose());

    test('starts off, with the words handed to the engine', () {
      expect(vc.voiceAvailable, isTrue);
      expect(e2.voiceEnabled, isFalse);
      expect(e2.voiceWords, [10, 11, 12, 13]);
    });

    test('switching on, volume and click muting reach the engine', () {
      vc.setVoiceEnabled(true);
      expect(e2.voiceEnabled, isTrue);
      vc.setVoiceGain(0.6);
      expect(e2.voiceGain, 0.6);
      vc.setClickMuted(true);
      expect(e2.voiceMuteClick, isTrue);
    });

    test('turning the voice off un-mutes the click so it is never silent', () {
      vc.setVoiceEnabled(true);
      vc.setClickMuted(true);
      vc.setVoiceEnabled(false);
      expect(vc.clickMuted, isFalse);
      expect(e2.voiceMuteClick, isFalse);
    });

    test(
      'counting during the count-in only reaches the engine and the summary',
      () {
        expect(
          vc.voiceCountInOnly,
          isFalse,
          reason: 'counting through the song is the default',
        );
        vc.setVoiceEnabled(true);
        vc.setVoiceCountInOnly(true);
        expect(e2.voiceCountInOnly, isTrue);
        expect(voiceSummary(vc), 'Count-in');
        vc.setVoiceCountInOnly(false);
        expect(e2.voiceCountInOnly, isFalse);
        expect(voiceSummary(vc), 'Counting');
      },
    );

    test('muting the click is ignored while the voice is off', () {
      vc.setClickMuted(true);
      expect(vc.clickMuted, isFalse);
    });

    test('without a voice library the voice cannot be enabled', () {
      c.setVoiceEnabled(true);
      expect(c.voiceAvailable, isFalse);
      expect(c.voiceEnabled, isFalse);
    });
  });

  group('section cues', () {
    test('are on by default and handed to the engine with the words', () {
      final e2 = FakeEngine();
      final cc = MetronomeController(
        e2,
        testLibrary,
        cues: const CueLibrary([7, 8, 9, 10, 11, 12, 13, 14, 15, 16]),
      );
      addTearDown(cc.dispose);
      expect(cc.cuesAvailable, isTrue);
      expect(cc.cuesEnabled, isTrue);
      expect(e2.cuesEnabled, isTrue);
      expect(e2.cueWords.length, 10);
      cc.setCuesEnabled(false);
      expect(e2.cuesEnabled, isFalse);
      cc.setVoiceGain(0.5);
      expect(e2.cuesGain, 0.5, reason: 'one volume for all voice');
      cc.previewCue(CueWord.outro);
      expect(e2.cuePreviews, [CueWord.outro]);
    });

    test('without recordings the engine is told cues are off', () {
      expect(c.cuesAvailable, isFalse);
      expect(engine.cuesEnabled, isFalse);
    });
  });

  test('play/stop drive the engine and reset the position', () {
    c.togglePlay();
    expect(c.playing, isTrue);
    expect(engine.running, isTrue);
    c.togglePlay();
    expect(c.playing, isFalse);
    expect(engine.running, isFalse);
    expect(c.position.beat, 0);
  });

  test('role updates and previews reach the engine', () {
    const s = RoleSettings(soundId: 2, semitones: 5, decayMs: 80, gain: 0.7);
    c.updateRole(SoundRole.beat, s);
    expect(engine.roles[SoundRole.beat], s);
    expect(c.role(SoundRole.beat), s);
    c.previewRole(SoundRole.countInAccent);
    expect(engine.previews, [SoundRole.countInAccent]);
  });

  test('tempo changes while playing reach the engine without restarting', () {
    c.play();
    c.setBpm(150);
    expect(engine.song.single.bpmStart, 150);
    expect(engine.startCount, 1);
  });
}
