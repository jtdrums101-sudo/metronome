import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:metronome_app/engine/fake_engine.dart';
import 'package:metronome_app/platform/playback_keeper.dart';
import 'package:metronome_app/songs/song.dart';
import 'package:metronome_app/state/metronome_controller.dart';

import 'controller_test.dart' show testLibrary;

class RecordingKeeper implements PlaybackKeeper {
  final List<String> calls = [];
  @override
  void Function(String command)? onCommand;
  @override
  Future<void> start({required String label, int? bpm}) async =>
      calls.add(bpm == null ? 'start:$label' : 'start:$label@$bpm');
  @override
  Future<void> stop() async => calls.add('stop');
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('AndroidPlaybackKeeper (method channel)', () {
    const channel = MethodChannel('metronome/playback');
    final calls = <MethodCall>[];
    Object? Function(MethodCall)? behaviour;

    setUp(() {
      calls.clear();
      behaviour = null;
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        channel,
        (call) async {
          calls.add(call);
          final b = behaviour?.call(call);
          return b;
        },
      );
    });
    tearDown(() => TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
        .setMockMethodCallHandler(channel, null));

    test('asks for notification permission once, then starts the service with the label', () async {
      final k = AndroidPlaybackKeeper();
      await k.start(label: 'Playing My song');
      await k.start(label: 'Metronomex is running');
      expect(calls.map((c) => c.method),
          ['requestNotificationPermission', 'start', 'start'],
          reason: 'permission is requested only the first time');
      expect(calls[1].arguments, {'text': 'Playing My song'});
      expect(calls[2].arguments, {'text': 'Metronomex is running'});
    });

    test('the tempo goes along only when given, and button presses reach onCommand', () async {
      final k = AndroidPlaybackKeeper();
      await k.start(label: 'x', bpm: 100);
      expect(calls.last.arguments, {'text': 'x', 'bpm': 100});
      final got = <String>[];
      k.onCommand = got.add;
      await TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.handlePlatformMessage(
        'metronome/playback',
        const StandardMethodCodec().encodeMethodCall(const MethodCall('command', 'tempoUp')),
        (_) {},
      );
      expect(got, ['tempoUp']);
    });

    test('stop tells the service to stop', () async {
      await AndroidPlaybackKeeper().stop();
      expect(calls.single.method, 'stop');
    });

    test('a failure to start the service never breaks the metronome', () async {
      behaviour = (call) {
        if (call.method == 'start') throw PlatformException(code: 'start_failed', message: 'boom');
        return null;
      };
      await AndroidPlaybackKeeper().start(label: 'x'); // must not throw
      behaviour = (call) => throw PlatformException(code: 'stop_failed', message: 'boom');
      await AndroidPlaybackKeeper().stop(); // must not throw
    });

    test('on a platform without the service (no plugin) nothing happens', () async {
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(channel, null);
      final k = AndroidPlaybackKeeper();
      await k.start(label: 'x');
      await k.stop();
    });
  });

  group('the controller drives the keeper', () {
    late FakeEngine engine;
    late RecordingKeeper keeper;
    late MetronomeController c;
    setUp(() {
      engine = FakeEngine();
      keeper = RecordingKeeper();
      c = MetronomeController(engine, testLibrary, keeper: keeper);
    });
    tearDown(() => c.dispose());

    test('live metronome: start on play, stop on stop', () async {
      c.play();
      expect(keeper.calls, ['start:Metronomex is running@120']);
      c.stop();
      expect(keeper.calls, ['start:Metronomex is running@120', 'stop']);
    });

    test('a song names itself in the notification', () {
      c.playSong(const Song(id: 's', name: 'Blue Monk', sections: [SongSection()]));
      expect(keeper.calls, ['start:Playing Blue Monk']);
      c.stop();
    });

    test('stop while nothing plays does not touch the service', () {
      c.stop();
      expect(keeper.calls, isEmpty);
    });

    test('switching from the metronome to a song restarts without a stop in between', () {
      c.play();
      c.playSong(const Song(id: 's', name: 'S', sections: [SongSection()]));
      expect(keeper.calls, ['start:Metronomex is running@120', 'start:Playing S']);
      c.stop();
    });

    test('when a song ends by itself the service is stopped too', () async {
      c.playSong(const Song(id: 's', name: 'S', sections: [SongSection()]));
      engine.running = false; // engine reached the end
      await Future<void>.delayed(const Duration(milliseconds: 120));
      expect(keeper.calls.last, 'stop');
      expect(c.playing, isFalse);
    });

    test('the banner shows the tempo and follows tempo changes while the metronome plays', () {
      c.play();
      c.setBpm(90);
      expect(keeper.calls.last, 'start:Metronomex is running@90');
      c.stop();
    });

    test('banner buttons: tempo down/up by 1, stop', () {
      c.play();
      keeper.onCommand!('tempoUp');
      expect(c.bpm, 121);
      keeper.onCommand!('tempoDown');
      keeper.onCommand!('tempoDown');
      expect(c.bpm, 119);
      expect(keeper.calls.last, 'start:Metronomex is running@119');
      keeper.onCommand!('stop');
      expect(c.playing, isFalse);
      expect(keeper.calls.last, 'stop');
    });

    test('a song has no tempo buttons: the banner shows no tempo and ignores them', () {
      c.playSong(const Song(id: 's', name: 'S', sections: [SongSection()]));
      final bpm = c.bpm;
      keeper.onCommand!('tempoUp');
      expect(c.bpm, bpm);
      expect(keeper.calls.last, 'start:Playing S');
      c.stop();
    });

    test('tempo buttons do nothing while stopped', () {
      keeper.onCommand!('tempoUp');
      expect(c.bpm, 120);
      expect(keeper.calls, isEmpty);
    });

    test('disposing while playing stops the service', () {
      final k2 = RecordingKeeper();
      final c2 = MetronomeController(FakeEngine(), testLibrary, keeper: k2);
      c2.play();
      c2.dispose();
      expect(k2.calls, ['start:Metronomex is running@120', 'stop']);
    });
  });
}
